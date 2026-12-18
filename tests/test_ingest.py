"""
Tests unitaires du script d'ingestion (pytest).

On travaille sur un petit DataFrame FICTIF (comme au TP 2 du cours) :
un doublon, un bilan négatif et une date invalide doivent être rejetés,
les lignes correctes doivent passer avec les bons types.
Aucun accès réseau ni cloud n'est nécessaire.

Lancer :  make test   (ou : python -m pytest -q tests)
"""

from __future__ import annotations

import zipfile
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import pyarrow.parquet as pq
import pytest

import ingest_ged as ig

INGESTED_AT = datetime(2026, 12, 17, 10, 0, tzinfo=timezone.utc)


def make_row(**overrides) -> dict:
    """Un événement fictif valide (toutes les colonnes du contrat, en texte comme dans le CSV)."""
    row = {
        "id": "1001", "relid": "COD-2024-3-1", "year": "2024", "active_year": "1",
        "code_status": "Clear", "type_of_violence": "3",
        "conflict_new_id": "5003", "conflict_name": "Conflit fictif",
        "dyad_new_id": "6201", "dyad_name": "Groupe fictif A - Civilians",
        "side_a_new_id": "201", "side_a": "Groupe fictif A",
        "side_b_new_id": "1", "side_b": "Civilians",
        "number_of_sources": "2", "source_article": "Source fictive",
        "where_prec": "2", "where_coordinates": "Lieu fictif",
        "adm_1": "Ituri province", "adm_2": "Djugu territory",
        "latitude": "1.80", "longitude": "30.10", "priogrid_gid": "0",
        "country": "DR Congo (Zaire)", "country_id": "490", "region": "Africa",
        "event_clarity": "1", "date_prec": "1",
        "date_start": "2024-03-15 00:00:00.000", "date_end": "2024-03-15 00:00:00.000",
        "deaths_a": "0", "deaths_b": "0", "deaths_civilians": "5", "deaths_unknown": "1",
        "best": "6", "high": "8", "low": "6", "gwnoa": "", "gwnob": "",
    }
    row.update(overrides)
    return row


def frame(*rows: dict) -> pd.DataFrame:
    return pd.DataFrame(list(rows)).astype(str)


def run(df: pd.DataFrame, seen=None) -> ig.ChunkResult:
    return ig.process_chunk(df, set() if seen is None else seen, "test", INGESTED_AT)


# --- URL de la source --------------------------------------------------------

def test_url_version_annuelle():
    assert ig.build_source_url("26.1") == "https://ucdp.uu.se/downloads/ged/ged261-csv.zip"


def test_url_version_candidate_mensuelle():
    assert ig.build_source_url("26.0.10") == "https://ucdp.uu.se/downloads/candidateged/GEDEvent_v26_0_10.csv"


def test_url_version_illisible():
    with pytest.raises(ValueError):
        ig.build_source_url("vingt-six")


# --- Contrat de schéma -------------------------------------------------------

def test_contrat_de_schema_colonne_manquante():
    cols = [c for c in ig.REQUIRED_COLUMNS if c != "deaths_civilians"]
    with pytest.raises(ig.SchemaContractError, match="deaths_civilians"):
        ig.check_schema(cols)


def test_noms_de_colonnes_normalises():
    assert ig.normalize_columns([" ID ", "Date_Start"]) == ["id", "date_start"]


# --- Les 3 rejets demandés par la fiche du groupe ----------------------------

def test_doublon_bilan_negatif_et_date_invalide_sont_rejetes():
    df = frame(
        make_row(id="1"),
        make_row(id="1"),                                          # doublon
        make_row(id="2", deaths_civilians="-5", best="1", low="1"),  # bilan négatif
        make_row(id="3", date_start="pas une date"),               # date invalide
        make_row(id="4"),
    )
    res = run(df)
    assert res.clean["id"].tolist() == [1, 4]
    motifs = dict(zip(res.rejected["id"], res.rejected[ig.REJECT_REASON_COLUMN]))
    assert "doublon_id" in motifs["1"]
    assert "bilan_negatif" in motifs["2"]
    assert "date_invalide:date_start" in motifs["3"]


def test_doublon_entre_deux_morceaux():
    seen = set()
    run(frame(make_row(id="7")), seen)
    res = run(frame(make_row(id="7"), make_row(id="8")), seen)
    assert res.clean["id"].tolist() == [8]
    assert res.rejected[ig.REJECT_REASON_COLUMN].tolist() == ["doublon_id"]


# --- Autres règles de qualité ------------------------------------------------

@pytest.mark.parametrize(
    "overrides, motif",
    [
        ({"low": "9"}, "bilan_low_best_high"),
        ({"high": "2"}, "bilan_low_best_high"),
        ({"best": "7", "high": "9"}, "bilan_somme_differente_de_best"),
        ({"latitude": "123"}, "coordonnees_invalides"),
        ({"longitude": ""}, "coordonnees_invalides"),
        ({"type_of_violence": "4"}, "type_violence_invalide"),
        ({"deaths_a": "abc"}, "valeur_illisible:deaths_a"),
        ({"id": ""}, "id_manquant"),
        ({"date_end": "2024-03-01"}, "date_fin_avant_debut"),
    ],
)
def test_regles_de_qualite(overrides, motif):
    res = run(frame(make_row(**overrides)))
    assert res.clean.empty
    assert motif in res.rejected[ig.REJECT_REASON_COLUMN].iloc[0]


def test_bilans_vides_comptent_zero_comme_dans_dbt():
    res = run(frame(make_row(deaths_a="", deaths_b="")))
    assert len(res.clean) == 1
    assert pd.isna(res.clean["deaths_a"].iloc[0])


def test_types_et_colonnes_techniques():
    res = run(frame(make_row(gwnoa="490")))
    row = res.clean.iloc[0]
    assert row["id"] == 1001 and str(res.clean["id"].dtype) == "Int64"
    assert isinstance(row["latitude"], float)
    assert row["date_start"].isoformat() == "2024-03-15"
    assert row["_ged_version"] == "test"
    assert row["_ingested_at"] == pd.Timestamp(INGESTED_AT)
    assert row["gwnob"] is pd.NA  # texte vide -> NULL


def test_ligne_rejetee_garde_ses_valeurs_d_origine():
    res = run(frame(make_row(id="5", deaths_a="abc")))
    assert res.rejected["deaths_a"].iloc[0] == "abc"


# --- Fichier complet : CSV -> Parquet ----------------------------------------

def write_csv(path: Path, rows: list[dict]) -> Path:
    pd.DataFrame(rows).to_csv(path, index=False)
    return path


def sample_rows() -> list[dict]:
    rows = [make_row(id=str(i)) for i in range(1, 11)]
    rows.append(make_row(id="3"))               # doublon, dans un autre morceau
    rows.append(make_row(id="99", best="-1"))  # bilan négatif
    return rows


def test_csv_vers_parquet(tmp_path):
    csv = write_csv(tmp_path / "ged.csv", sample_rows())
    rep = ig.transform_csv_to_parquet(csv, tmp_path / "out", "26.1", "test", chunk_size=4, ingested_at=INGESTED_AT)
    assert (rep.rows_read, rep.rows_written, rep.rows_rejected) == (12, 10, 2)
    assert rep.reject_reasons == {"doublon_id": 1, "bilan_negatif": 1, "bilan_low_best_high": 1, "bilan_somme_differente_de_best": 1}

    pf = pq.ParquetFile(rep.parquet_path)
    schema = pf.schema_arrow
    assert str(schema.field("id").type) == "int64"
    assert str(schema.field("date_start").type) == "date32[day]"
    assert str(schema.field("latitude").type) == "double"
    assert str(schema.field("_ingested_at").type) == "timestamp[us, tz=UTC]"
    assert str(schema.field("gwnoa").type) == "string"
    assert pf.metadata.row_group(0).column(0).compression == "SNAPPY"
    table = pq.read_table(rep.parquet_path)
    assert sorted(table.column("id").to_pylist()) == list(range(1, 11))

    rejected = pd.read_csv(rep.rejected_path, dtype=str)
    assert set(rejected["id"]) == {"3", "99"}
    assert ig.REJECT_REASON_COLUMN in rejected.columns


def test_idempotence_deux_executions_meme_resultat(tmp_path):
    csv = write_csv(tmp_path / "ged.csv", sample_rows())
    out = tmp_path / "out"
    first = ig.transform_csv_to_parquet(csv, out, "26.1", "test", ingested_at=INGESTED_AT)
    t1 = pq.read_table(first.parquet_path)
    second = ig.transform_csv_to_parquet(csv, out, "26.1", "test", ingested_at=INGESTED_AT)
    t2 = pq.read_table(second.parquet_path)
    assert t1.equals(t2)  # même chemin, fichier remplacé, aucun doublon ajouté
    assert len(list(out.glob("*.parquet"))) == 1


def test_csv_dans_un_zip(tmp_path):
    csv = write_csv(tmp_path / "GEDEvent_v26_1.csv", sample_rows())
    archive = tmp_path / "ged261-csv.zip"
    with zipfile.ZipFile(archive, "w") as zf:
        zf.write(csv, csv.name)
    extracted = ig.extract_csv(archive, tmp_path / "x")
    assert extracted.name == "GEDEvent_v26_1.csv"


def test_main_local_sans_cloud(tmp_path, capsys):
    csv = write_csv(tmp_path / "ged.csv", sample_rows())
    code = ig.main(["--source-url", str(csv), "--ged-version", "26.1", "--no-upload",
                    "--output-dir", str(tmp_path / "bronze"), "--max-reject-ratio", "0.5"])
    assert code == 0
    assert (tmp_path / "bronze" / "version=26.1" / "ged_events.parquet").exists()
    assert (tmp_path / "bronze" / "version=26.1" / "quality_report.json").exists()
    assert '::{"outputs"' in capsys.readouterr().out
    assert csv.exists()  # le fichier source n'est jamais supprimé


def test_main_echoue_si_trop_de_rejets(tmp_path):
    csv = write_csv(tmp_path / "ged.csv", sample_rows())
    code = ig.main(["--source-url", str(csv), "--no-upload", "--output-dir", str(tmp_path / "b"),
                    "--max-reject-ratio", "0.01"])
    assert code == 3


def test_main_echoue_si_colonne_manquante(tmp_path):
    df = pd.DataFrame([make_row()]).drop(columns=["adm_1"])
    csv = tmp_path / "ged.csv"
    df.to_csv(csv, index=False)
    assert ig.main(["--source-url", str(csv), "--no-upload", "--output-dir", str(tmp_path / "b")]) == 2
