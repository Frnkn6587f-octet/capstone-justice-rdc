#!/usr/bin/env python3
"""
Ingestion UCDP GED -> Data Lake (couche Bronze) du groupe Justice.

Ce script fait les 6 étapes prévues dans la répartition des tâches :
  1. télécharger (et décompresser) le fichier CSV de la version GED demandée ;
  2. vérifier le contrat de schéma : toutes les colonnes attendues sont présentes ;
  3. convertir les types (pd.to_numeric / pd.to_datetime avec errors="coerce") ;
  4. contrôles qualité : doublons sur id, bilans négatifs, low <= best <= high,
     best = somme des 4 bilans, coordonnées plausibles, dates lisibles.
     Les lignes rejetées sont gardées avec leur motif dans un fichier à part ;
  5. ajouter les colonnes techniques _ingested_at et _ged_version ;
  6. écrire en Parquet (pyarrow, compression snappy), puis envoyer vers
     gs://<bucket>/bronze/ucdp_ged/version=<v>/ged_events.parquet

Le fichier mondial est gardé en entier (le filtre RDC se fait dans dbt) :
c'est la dimension « Volume » du projet. Pour ne pas saturer la mémoire,
le CSV est lu par morceaux (chunks) et le Parquet est écrit au fil de l'eau.

Idempotence : pour une même version, le chemin GCS est toujours le même et
le fichier est remplacé. Relancer le script deux fois donne le même résultat.

Exemples :
    python ingest_ged.py --ged-version 26.1 --bucket justice-rdc-lake-xxxx
    python ingest_ged.py --source-url file:///chemin/ged.csv --no-upload   # test local
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import shutil
import sys
import zipfile
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable
from urllib.parse import urlparse

import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq

log = logging.getLogger("ingest_ged")

# ---------------------------------------------------------------------------
# Paramètres
# ---------------------------------------------------------------------------

DEFAULT_GED_VERSION = "26.1"
# Page officielle : https://ucdp.uu.se/downloads/
# Version annuelle 26.1 : https://ucdp.uu.se/downloads/ged/ged261-csv.zip
# Version « Candidate » mensuelle 26.0.10 : https://ucdp.uu.se/downloads/candidateged/GEDEvent_v26_0_10.csv
DEFAULT_BASE_URL = "https://ucdp.uu.se/downloads"
BRONZE_PREFIX = "bronze/ucdp_ged"
CHUNK_SIZE = 100_000
USER_AGENT = "justice-rdc-capstone/1.0 (projet universitaire)"

# --- Contrat de schéma ------------------------------------------------------
# Colonnes OBLIGATOIRES : celles que lit le modèle dbt stg_ged_events.
# Si l'une manque, le script s'arrête (mieux vaut échouer que charger un fichier faux).
REQUIRED_COLUMNS = [
    "id", "relid", "year", "type_of_violence",
    "conflict_new_id", "conflict_name", "dyad_new_id", "dyad_name",
    "side_a_new_id", "side_a", "side_b_new_id", "side_b",
    "number_of_sources", "where_prec", "where_coordinates",
    "adm_1", "adm_2", "latitude", "longitude",
    "country", "country_id", "event_clarity", "date_prec",
    "date_start", "date_end",
    "deaths_a", "deaths_b", "deaths_civilians", "deaths_unknown",
    "best", "high", "low", "gwnoa", "gwnob",
]

# Types cibles. Toute colonne non listée (texte des sources, région, géométrie...)
# reste en texte : le schéma du Parquet est donc toujours le même, d'une version à l'autre.
INT_COLUMNS = [
    "id", "year", "active_year", "type_of_violence",
    "conflict_new_id", "dyad_new_id", "side_a_new_id", "side_b_new_id",
    "number_of_sources", "where_prec", "priogrid_gid", "country_id",
    "event_clarity", "date_prec",
    "deaths_a", "deaths_b", "deaths_civilians", "deaths_unknown",
    "best", "high", "low",
]
FLOAT_COLUMNS = ["latitude", "longitude"]
DATE_COLUMNS = ["date_start", "date_end"]
DEATH_COLUMNS = ["deaths_a", "deaths_b", "deaths_civilians", "deaths_unknown", "best", "low", "high"]
VALID_VIOLENCE_TYPES = {1, 2, 3}

REJECT_REASON_COLUMN = "motif_rejet"


class SchemaContractError(Exception):
    """Le fichier ne respecte pas le contrat de schéma."""


class QualityGateError(Exception):
    """Trop de lignes rejetées : on refuse de publier le fichier."""


# ---------------------------------------------------------------------------
# 1. Téléchargement
# ---------------------------------------------------------------------------

def build_source_url(ged_version: str, base_url: str = DEFAULT_BASE_URL) -> str:
    """Construit l'URL officielle UCDP à partir du numéro de version.

    - version annuelle « 26.1 »        -> <base>/ged/ged261-csv.zip
    - version Candidate « 26.0.10 »    -> <base>/candidateged/GEDEvent_v26_0_10.csv
    """
    v = ged_version.strip()
    parts = v.split(".")
    if not all(p.isdigit() for p in parts) or len(parts) not in (2, 3):
        raise ValueError(f"Version GED illisible : {ged_version!r} (attendu ex. 26.1 ou 26.0.10)")
    base = base_url.rstrip("/")
    if len(parts) == 2:
        return f"{base}/ged/ged{parts[0]}{parts[1]}-csv.zip"
    return f"{base}/candidateged/GEDEvent_v{'_'.join(parts)}.csv"


def download(source: str, dest_dir: Path, timeout: int = 300) -> Path:
    """Télécharge la source (http(s), file:// ou chemin local) dans dest_dir."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    parsed = urlparse(source)

    if parsed.scheme in ("", "file"):
        local = Path(parsed.path if parsed.scheme == "file" else source)
        if not local.exists():
            raise FileNotFoundError(f"Fichier source introuvable : {local}")
        target = dest_dir / local.name
        if local.resolve() != target.resolve():
            shutil.copyfile(local, target)
        return target

    import requests  # importé ici : inutile pour les tests locaux

    target = dest_dir / (Path(parsed.path).name or "ged_download")
    log.info("Téléchargement de %s", source)
    with requests.get(source, stream=True, timeout=timeout, headers={"User-Agent": USER_AGENT}) as resp:
        resp.raise_for_status()
        with open(target, "wb") as fh:
            for block in resp.iter_content(chunk_size=1 << 20):
                fh.write(block)
    log.info("Téléchargé : %s (%.1f Mo)", target.name, target.stat().st_size / 1e6)
    return target


def extract_csv(path: Path, dest_dir: Path) -> Path:
    """Si le fichier est un zip, en extrait le CSV ; sinon le renvoie tel quel."""
    if not zipfile.is_zipfile(path):
        return path
    dest_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path) as zf:
        csv_names = [n for n in zf.namelist() if n.lower().endswith(".csv") and not n.startswith("__MACOSX")]
        if not csv_names:
            raise SchemaContractError(f"Aucun fichier CSV dans l'archive {path.name}")
        # S'il y en a plusieurs, on prend le plus gros (le fichier d'événements).
        name = max(csv_names, key=lambda n: zf.getinfo(n).file_size)
        out = dest_dir / Path(name).name
        with zf.open(name) as src, open(out, "wb") as dst:
            shutil.copyfileobj(src, dst)
    log.info("Extrait : %s (%.1f Mo)", out.name, out.stat().st_size / 1e6)
    return out


# ---------------------------------------------------------------------------
# 2. Contrat de schéma
# ---------------------------------------------------------------------------

def normalize_columns(columns: Iterable[str]) -> list[str]:
    """Noms de colonnes en minuscules, sans espaces autour (convention de la table brute)."""
    return [str(c).strip().lower() for c in columns]


def check_schema(columns: Iterable[str]) -> None:
    missing = [c for c in REQUIRED_COLUMNS if c not in set(columns)]
    if missing:
        raise SchemaContractError("Colonnes obligatoires absentes du fichier GED : " + ", ".join(missing))


# ---------------------------------------------------------------------------
# 3 + 4. Typage et contrôles qualité
# ---------------------------------------------------------------------------

@dataclass
class ChunkResult:
    clean: pd.DataFrame
    rejected: pd.DataFrame


def _is_blank(series: pd.Series) -> pd.Series:
    return series.isna() | (series.astype("string").str.strip() == "")


def coerce_types(raw: pd.DataFrame) -> tuple[pd.DataFrame, pd.Series]:
    """Convertit les colonnes connues. Renvoie (df typé, motifs) où motifs note
    chaque valeur non vide devenue illisible (ex. « abc » dans deaths_a)."""
    df = raw.copy()
    reasons = pd.Series("", index=df.index, dtype="object")

    def note(mask: pd.Series, label: str) -> None:
        reasons.loc[mask] = reasons.loc[mask] + label + ";"

    for col in INT_COLUMNS + FLOAT_COLUMNS:
        if col not in df.columns:
            continue
        blank = _is_blank(raw[col])
        num = pd.to_numeric(raw[col].astype("string").str.strip().str.lower().replace({"true": "1", "false": "0"}), errors="coerce")
        note(num.isna() & ~blank, f"valeur_illisible:{col}")
        if col in INT_COLUMNS:
            # Un entier stocké « 3.0 » est accepté ; « 3.5 » ne l'est pas.
            not_integer = num.notna() & (num % 1 != 0)
            note(not_integer, f"valeur_non_entiere:{col}")
            num = num.where(~not_integer)
            df[col] = num.round().astype("Int64")
        else:
            df[col] = num.astype("float64")

    for col in DATE_COLUMNS:
        if col not in df.columns:
            continue
        parsed = pd.to_datetime(raw[col], errors="coerce", format="mixed")
        note(parsed.isna(), f"date_invalide:{col}")  # une date vide est aussi rejetée
        df[col] = parsed.dt.date

    # Tout le reste en texte (vide -> NULL)
    for col in df.columns:
        if col in INT_COLUMNS or col in FLOAT_COLUMNS or col in DATE_COLUMNS:
            continue
        text = raw[col].astype("string").str.strip()
        df[col] = text.where(text != "", pd.NA)

    return df, reasons


def quality_checks(df: pd.DataFrame, seen_ids: set[int]) -> pd.Series:
    """Règles de qualité. Renvoie le motif de rejet de chaque ligne ('' = ligne valide).

    seen_ids : ids déjà vus dans les morceaux précédents (doublons entre morceaux).
    La première occurrence d'un id est gardée, les suivantes sont rejetées.
    """
    reasons = pd.Series("", index=df.index, dtype="object")

    def note(mask: pd.Series, label: str) -> None:
        mask = mask.fillna(False).astype(bool)
        reasons.loc[mask] = reasons.loc[mask] + label + ";"

    ids = df["id"]
    note(ids.isna(), "id_manquant")
    dup_in_chunk = ids.notna() & ids.duplicated(keep="first")
    dup_previous = ids.notna() & ids.isin(seen_ids)
    note(dup_in_chunk | dup_previous, "doublon_id")

    deaths = df[DEATH_COLUMNS].fillna(0)  # même règle que dbt : un bilan vide compte 0
    note((deaths < 0).any(axis=1), "bilan_negatif")
    note(~((deaths["low"] <= deaths["best"]) & (deaths["best"] <= deaths["high"])), "bilan_low_best_high")
    total = deaths["deaths_a"] + deaths["deaths_b"] + deaths["deaths_civilians"] + deaths["deaths_unknown"]
    note(deaths["best"] != total, "bilan_somme_differente_de_best")

    lat, lon = df["latitude"], df["longitude"]
    note(lat.isna() | lon.isna() | ~lat.between(-90, 90) | ~lon.between(-180, 180), "coordonnees_invalides")

    note(~df["type_of_violence"].isin(VALID_VIOLENCE_TYPES), "type_violence_invalide")

    start, end = df["date_start"], df["date_end"]
    both = start.notna() & end.notna()
    note(both & (pd.to_datetime(end, errors="coerce") < pd.to_datetime(start, errors="coerce")), "date_fin_avant_debut")

    return reasons


def process_chunk(raw: pd.DataFrame, seen_ids: set[int], ged_version: str, ingested_at: datetime) -> ChunkResult:
    """Typage + contrôles qualité + colonnes techniques sur un morceau du fichier."""
    raw = raw.copy()
    raw.columns = normalize_columns(raw.columns)
    typed, coercion_reasons = coerce_types(raw)
    reasons = coercion_reasons + quality_checks(typed, seen_ids)
    bad = reasons != ""

    rejected = raw.loc[bad].copy()
    rejected[REJECT_REASON_COLUMN] = reasons[bad].str.rstrip(";")

    clean = typed.loc[~bad].copy()
    clean["_ingested_at"] = pd.Timestamp(ingested_at)
    clean["_ged_version"] = ged_version

    # On mémorise les ids gardés ET rejetés (un id déjà vu reste un doublon)
    seen_ids.update(int(i) for i in typed["id"].dropna().tolist())
    return ChunkResult(clean=clean, rejected=rejected)


# ---------------------------------------------------------------------------
# 5 + 6. Parquet
# ---------------------------------------------------------------------------

def arrow_schema(columns: list[str]) -> pa.Schema:
    """Schéma Parquet fixe : mêmes types à chaque exécution (pas de devinette)."""
    fields = []
    for col in columns:
        if col in INT_COLUMNS:
            typ = pa.int64()
        elif col in FLOAT_COLUMNS:
            typ = pa.float64()
        elif col in DATE_COLUMNS:
            typ = pa.date32()
        elif col == "_ingested_at":
            typ = pa.timestamp("us", tz="UTC")
        else:
            typ = pa.string()
        fields.append(pa.field(col, typ))
    return pa.schema(fields)


@dataclass
class IngestReport:
    ged_version: str
    source: str
    ingested_at: str
    rows_read: int = 0
    rows_written: int = 0
    rows_rejected: int = 0
    reject_reasons: dict[str, int] = field(default_factory=dict)
    parquet_path: str = ""
    rejected_path: str = ""
    gcs_uri: str = ""

    @property
    def reject_ratio(self) -> float:
        return self.rows_rejected / self.rows_read if self.rows_read else 0.0


def transform_csv_to_parquet(
    csv_path: Path,
    out_dir: Path,
    ged_version: str,
    source: str,
    chunk_size: int = CHUNK_SIZE,
    ingested_at: datetime | None = None,
) -> IngestReport:
    """Lit le CSV par morceaux et écrit ged_events.parquet + rejected_rows.csv."""
    ingested_at = ingested_at or datetime.now(timezone.utc).replace(microsecond=0)
    out_dir.mkdir(parents=True, exist_ok=True)
    parquet_path = out_dir / "ged_events.parquet"
    rejected_path = out_dir / "rejected_rows.csv"
    for p in (parquet_path, rejected_path):
        p.unlink(missing_ok=True)

    report = IngestReport(ged_version=ged_version, source=source, ingested_at=ingested_at.isoformat())
    seen_ids: set[int] = set()
    writer: pq.ParquetWriter | None = None
    schema: pa.Schema | None = None
    rejected_header_written = False

    # dtype=str : on lit TOUT en texte, puis on convertit nous-mêmes (étape 3).
    reader = pd.read_csv(csv_path, dtype=str, keep_default_na=False, chunksize=chunk_size, encoding="utf-8")
    try:
        for i, raw in enumerate(reader):
            if i == 0:
                check_schema(normalize_columns(raw.columns))
            result = process_chunk(raw, seen_ids, ged_version, ingested_at)
            report.rows_read += len(raw)
            report.rows_written += len(result.clean)
            report.rows_rejected += len(result.rejected)

            for motifs in result.rejected[REJECT_REASON_COLUMN]:
                for motif in motifs.split(";"):
                    key = motif.split(":")[0]
                    report.reject_reasons[key] = report.reject_reasons.get(key, 0) + 1

            if schema is None:
                schema = arrow_schema(list(result.clean.columns))
                writer = pq.ParquetWriter(parquet_path, schema, compression="snappy")
            table = pa.Table.from_pandas(result.clean[schema.names], schema=schema, preserve_index=False)
            writer.write_table(table)

            if len(result.rejected):
                result.rejected.to_csv(rejected_path, mode="a", index=False, header=not rejected_header_written)
                rejected_header_written = True
            log.info("Morceau %d : %d lignes lues, %d gardées, %d rejetées", i + 1, len(raw), len(result.clean), len(result.rejected))
    finally:
        if writer is not None:
            writer.close()

    if report.rows_read == 0:
        raise SchemaContractError(f"Le fichier {csv_path.name} ne contient aucune ligne")

    report.parquet_path = str(parquet_path)
    report.rejected_path = str(rejected_path) if rejected_header_written else ""
    return report


# ---------------------------------------------------------------------------
# Envoi vers GCS et chargement direct BigQuery (plan B)
# ---------------------------------------------------------------------------

def gcs_prefix(bucket: str, ged_version: str) -> str:
    return f"gs://{bucket}/{BRONZE_PREFIX}/version={ged_version}"


def upload_to_gcs(report: IngestReport, bucket_name: str, project: str | None = None) -> str:
    """Envoie le Parquet (et les rejets + le rapport) toujours au même chemin pour une version."""
    from google.cloud import storage

    client = storage.Client(project=project)
    bucket = client.bucket(bucket_name)
    prefix = f"{BRONZE_PREFIX}/version={report.ged_version}"

    def put(local: str, name: str) -> None:
        blob = bucket.blob(f"{prefix}/{name}")
        blob.upload_from_filename(local)
        log.info("Envoyé : gs://%s/%s", bucket_name, blob.name)

    put(report.parquet_path, "ged_events.parquet")
    # On supprime un ancien fichier de rejets s'il n'y en a plus (idempotence)
    old = bucket.blob(f"{prefix}/rejected_rows.csv")
    if report.rejected_path:
        put(report.rejected_path, "rejected_rows.csv")
    elif old.exists():
        old.delete()

    report.gcs_uri = f"gs://{bucket_name}/{prefix}/ged_events.parquet"
    report_path = Path(report.parquet_path).with_name("quality_report.json")
    report_path.write_text(json.dumps(report_dict(report), indent=2, ensure_ascii=False), encoding="utf-8")
    put(str(report_path), "quality_report.json")
    return report.gcs_uri


def load_parquet_to_bigquery(parquet_path: str, project: str, dataset: str, table: str, location: str) -> int:
    """Plan B (BigQuery Sandbox, sans GCS) : charge le Parquet local en remplaçant la table."""
    from google.cloud import bigquery

    client = bigquery.Client(project=project, location=location)
    job_config = bigquery.LoadJobConfig(
        source_format=bigquery.SourceFormat.PARQUET,
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
    )
    with open(parquet_path, "rb") as fh:
        job = client.load_table_from_file(fh, f"{project}.{dataset}.{table}", job_config=job_config)
    job.result()
    return client.get_table(f"{project}.{dataset}.{table}").num_rows


def report_dict(report: IngestReport) -> dict:
    return {
        "ged_version": report.ged_version,
        "source": report.source,
        "ingested_at": report.ingested_at,
        "rows_read": report.rows_read,
        "rows_written": report.rows_written,
        "rows_rejected": report.rows_rejected,
        "reject_ratio": round(report.reject_ratio, 6),
        "reject_reasons": report.reject_reasons,
        "gcs_uri": report.gcs_uri,
    }


# ---------------------------------------------------------------------------
# Ligne de commande
# ---------------------------------------------------------------------------

def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Ingestion UCDP GED vers la couche Bronze (Parquet).")
    p.add_argument("--ged-version", default=os.getenv("GED_VERSION", DEFAULT_GED_VERSION),
                   help="Version GED, ex. 26.1 (annuelle) ou 26.0.10 (Candidate mensuelle).")
    p.add_argument("--source-url", default=os.getenv("GED_SOURCE_URL") or None,
                   help="URL ou chemin du fichier. Par défaut, construit à partir de la version.")
    p.add_argument("--base-url", default=os.getenv("GED_BASE_URL", DEFAULT_BASE_URL))
    p.add_argument("--bucket", default=os.getenv("GCS_BUCKET"), help="Bucket GCS du Data Lake.")
    p.add_argument("--project", default=os.getenv("GCP_PROJECT_ID"))
    p.add_argument("--output-dir", default=os.getenv("INGEST_OUTPUT_DIR", "data/bronze"))
    p.add_argument("--max-reject-ratio", type=float, default=float(os.getenv("MAX_REJECT_RATIO", "0.05")),
                   help="Au-delà de cette part de lignes rejetées, on échoue (0.05 = 5 %%).")
    p.add_argument("--chunk-size", type=int, default=CHUNK_SIZE)
    p.add_argument("--no-upload", action="store_true", help="Ne pas envoyer vers GCS (test local).")
    p.add_argument("--load-bigquery", action="store_true",
                   help="Plan B : charger directement le Parquet local dans BigQuery (raw.ged_events).")
    p.add_argument("--bq-dataset", default=os.getenv("BQ_RAW_DATASET", "raw"))
    p.add_argument("--bq-table", default=os.getenv("BQ_RAW_TABLE", "ged_events"))
    p.add_argument("--location", default=os.getenv("GCP_LOCATION", "EU"))
    return p.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout)
    args = parse_args(argv)
    source = args.source_url or build_source_url(args.ged_version, args.base_url)
    out_dir = Path(args.output_dir) / f"version={args.ged_version}"
    download_dir = out_dir / "_download"

    try:
        downloaded = download(source, download_dir)
        csv_path = extract_csv(downloaded, download_dir)
        report = transform_csv_to_parquet(csv_path, out_dir, args.ged_version, source, args.chunk_size)
    except (SchemaContractError, ValueError, FileNotFoundError) as exc:
        log.error("%s", exc)
        return 2
    finally:
        shutil.rmtree(download_dir, ignore_errors=True)  # on ne garde pas le CSV brut (plusieurs centaines de Mo)

    log.info("Lignes lues : %d, écrites : %d, rejetées : %d (%.2f %%) %s",
             report.rows_read, report.rows_written, report.rows_rejected,
             100 * report.reject_ratio, report.reject_reasons)
    if report.reject_ratio > args.max_reject_ratio:
        log.error("Trop de lignes rejetées (%.2f %% > %.2f %%) : fichier non publié. Voir %s",
                  100 * report.reject_ratio, 100 * args.max_reject_ratio, report.rejected_path)
        return 3

    if not args.no_upload:
        if not args.bucket:
            log.error("Bucket GCS manquant : --bucket ou variable GCS_BUCKET (ou --no-upload pour un test local)")
            return 2
        upload_to_gcs(report, args.bucket, args.project)

    if args.load_bigquery:
        if not args.project:
            log.error("Projet manquant : --project ou variable GCP_PROJECT_ID")
            return 2
        n = load_parquet_to_bigquery(report.parquet_path, args.project, args.bq_dataset, args.bq_table, args.location)
        log.info("Table %s.%s remplacée : %d lignes", args.bq_dataset, args.bq_table, n)

    summary = report_dict(report)
    Path(report.parquet_path).with_name("quality_report.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    # Syntaxe Kestra : ces valeurs apparaissent comme « outputs » de la tâche dans l'interface.
    print("::" + json.dumps({"outputs": summary}) + "::")
    return 0


if __name__ == "__main__":
    sys.exit(main())
