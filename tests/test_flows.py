"""
Vérifie les flows Kestra sans lancer Kestra : syntaxe YAML et règles du projet
(retries, idempotence, planification mensuelle, entrée ged_version, enchaînement vers dbt).
"""

from pathlib import Path

import pytest
import yaml

FLOWS = Path(__file__).resolve().parents[1] / "orchestration" / "flows"


def load(name: str) -> dict:
    return yaml.safe_load((FLOWS / f"{name}.yml").read_text(encoding="utf-8"))


def all_tasks(tasks):
    for t in tasks:
        yield t
        for key in ("tasks", "then", "else"):
            if key in t:
                yield from all_tasks(t[key])


@pytest.mark.parametrize("name", ["ingest_ucdp_ged", "transform_dbt"])
def test_flow_valide(name):
    flow = load(name)
    assert flow["id"] == name
    assert flow["namespace"] == "justice.rdc"
    assert flow["concurrency"]["limit"] == 1


def test_ingestion_entree_version_et_planification_mensuelle():
    flow = load("ingest_ucdp_ged")
    inputs = {i["id"]: i for i in flow["inputs"]}
    assert inputs["ged_version"]["defaults"] == "26.1"
    (trigger,) = flow["triggers"]
    assert trigger["type"].endswith("trigger.Schedule")
    assert trigger["cron"] == "0 6 1 * *"


def test_ingestion_idempotente_et_resiliente():
    tasks = {t["id"]: t for t in all_tasks(load("ingest_ucdp_ged")["tasks"])}
    assert tasks["load_raw_table"]["writeDisposition"] == "WRITE_TRUNCATE"
    assert tasks["load_raw_table"]["format"] == "PARQUET"
    for task_id in ("ingest_to_lake", "load_raw_table"):
        assert tasks[task_id]["retry"]["maxAttempts"] == 3
    assert "duplicates_found" in tasks  # échec si la table brute contient des doublons


def test_ingestion_appelle_dbt():
    tasks = {t["id"]: t for t in all_tasks(load("ingest_ucdp_ged")["tasks"])}
    sub = tasks["transform"]
    assert sub["flowId"] == "transform_dbt" and sub["wait"] is True and sub["transmitFailed"] is True


def test_dbt_build_lance_modeles_et_tests():
    tasks = {t["id"]: t for t in all_tasks(load("transform_dbt")["tasks"])}
    assert "dbt build" in " ".join(tasks["dbt_build"]["commands"])
    assert tasks["dbt_build"]["env"]["DBT_TARGET"] == "prod"
    assert "dbt deps" in " ".join(tasks["dbt_deps"]["commands"])
