# Automatisation du projet Justice RDC.  Tapez « make » ou « make help » pour la liste.
# Toutes les valeurs (projet, bucket, mots de passe) viennent de .env : rien n'est écrit ici.

-include .env
export

SHELL := /bin/bash
PYTHON ?= python3
VENV := .venv
VENV_BIN := $(VENV)/bin
TF := terraform -chdir=terraform
KEY_FILE ?= $(if $(GOOGLE_CREDENTIALS_FILE),$(GOOGLE_CREDENTIALS_FILE),./secrets/gcp-sa-key.json)
KESTRA_URL ?= http://localhost:8080
TF_VARS := -var="project_id=$(GCP_PROJECT_ID)" -var="location=$(GCP_LOCATION)" -var="bucket_name=$(GCS_BUCKET)"

.DEFAULT_GOAL := help
.PHONY: help check-env setup infra key up flows ingest dbt dbt-docs ml all test test-dbt lint \
        proof down destroy ingest-sandbox infra-sandbox clean

help: ## Affiche cette aide
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

check-env:
	@test -f .env || (echo "Fichier .env absent : lancez « cp .env.example .env » puis remplissez-le." && exit 1)
	@test -n "$(GCP_PROJECT_ID)" || (echo "GCP_PROJECT_ID est vide dans .env" && exit 1)

setup: ## Crée l'environnement Python local (.venv) avec dbt, pytest et le script d'ingestion
	$(PYTHON) -m venv $(VENV)
	$(VENV_BIN)/pip install --upgrade pip
	$(VENV_BIN)/pip install -r requirements-dev.txt

infra: check-env ## Terraform : crée le bucket, les 3 datasets BigQuery et le compte de service
	@test -n "$(GCS_BUCKET)" || (echo "GCS_BUCKET est vide dans .env" && exit 1)
	$(TF) init -input=false
	$(TF) apply $(TF_VARS)

key: check-env ## Crée la clé JSON du compte de service dans secrets/ (hors de Git)
	@if [ -f "$(KEY_FILE)" ]; then \
		echo "La clé $(KEY_FILE) existe déjà : rien à faire."; \
	else \
		mkdir -p "$(dir $(KEY_FILE))" && \
		gcloud iam service-accounts keys create "$(KEY_FILE)" \
			--iam-account="$$($(TF) output -raw service_account_email)" --project="$(GCP_PROJECT_ID)" && \
		chmod 600 "$(KEY_FILE)" && \
		echo "Clé créée : $(KEY_FILE). Ne la commitez jamais (elle est dans .gitignore)."; \
	fi

up: check-env ## Démarre Kestra et Postgres (docker compose) et attend que Kestra réponde
	@test -f "$(KEY_FILE)" || (echo "Clé $(KEY_FILE) introuvable : lancez « make key » d'abord." && exit 1)
	docker compose up -d --build
	@echo "Attente de Kestra sur $(KESTRA_URL) ..."
	@for i in $$(seq 1 60); do \
		code=$$(curl -s -o /dev/null -w '%{http_code}' $(KESTRA_URL)/api/v1/configs || true); \
		if [ "$$code" = "200" ] || [ "$$code" = "401" ]; then echo "Kestra est prêt : $(KESTRA_URL)"; exit 0; fi; \
		sleep 5; \
	done; echo "Kestra ne répond pas encore : regardez « docker compose logs kestra »"; exit 1

flows: ## Recharge les flows après une modification de orchestration/flows/
	docker compose restart kestra

ingest: check-env ## Lance le flow Kestra complet (ingestion -> BigQuery -> dbt) et suit son exécution
	$(PYTHON) orchestration/scripts/run_flow.py ingest_ucdp_ged ged_version=$(GED_VERSION) $(if $(GED_SOURCE_URL),source_url=$(GED_SOURCE_URL),)

dbt: check-env ## Lance dbt depuis votre machine (cible dev = votre compte Google)
	cd dbt && cp -n profiles.yml.example profiles.yml || true
	cd dbt && DBT_PROFILES_DIR=. ../$(VENV_BIN)/dbt deps
	cd dbt && DBT_PROFILES_DIR=. ../$(VENV_BIN)/dbt build

ml: check-env ## Bonus BigQuery ML : entraîne le modèle ARIMA_PLUS et écrit les prévisions
	cd dbt && DBT_PROFILES_DIR=. ../$(VENV_BIN)/dbt run-operation train_arima_forecast

dbt-docs: check-env ## Génère la documentation dbt et l'ouvre sur http://localhost:8081 (capture du lineage)
	cd dbt && DBT_PROFILES_DIR=. ../$(VENV_BIN)/dbt docs generate
	cd dbt && DBT_PROFILES_DIR=. ../$(VENV_BIN)/dbt docs serve --port 8081

all: infra key up ingest ## Tout, de zéro : infrastructure, clé, Kestra, puis le pipeline complet

test: ## Tests unitaires pytest (script d'ingestion et flows) : aucun cloud nécessaire
	$(VENV_BIN)/python -m pytest

test-dbt: ## Construit et teste le projet dbt sur l'échantillon fictif (DuckDB, sans cloud)
	cd dbt && cp -n profiles.yml.example profiles.yml || true
	cd dbt && DBT_PROFILES_DIR=. DBT_TARGET=local ../$(VENV_BIN)/dbt deps
	cd dbt && DBT_PROFILES_DIR=. DBT_TARGET=local ../$(VENV_BIN)/dbt build

lint: ## Mêmes vérifications que la CI : terraform fmt/validate, dbt parse, docker compose config
	terraform -chdir=terraform fmt -check -recursive
	$(TF) init -backend=false -input=false >/dev/null
	$(TF) validate
	cd dbt && cp -n profiles.yml.example profiles.yml || true
	cd dbt && DBT_PROFILES_DIR=. GCP_PROJECT_ID=$${GCP_PROJECT_ID:-ci} ../$(VENV_BIN)/dbt deps >/dev/null
	cd dbt && DBT_PROFILES_DIR=. GCP_PROJECT_ID=$${GCP_PROJECT_ID:-ci} ../$(VENV_BIN)/dbt parse
	docker compose config --quiet && echo "docker-compose.yml : OK"

proof: check-env ## Preuve d'optimisation : octets lus avec et sans filtre de période (dry run)
	@echo "Sans filtre de période :"
	@bq query --project_id=$(GCP_PROJECT_ID) --location=$(GCP_LOCATION) --use_legacy_sql=false --dry_run \
		'select province, sum(deaths_civilians) from `$(GCP_PROJECT_ID).marts.fact_violence_events` group by province'
	@echo "Avec filtre sur 2024 (partition) :"
	@bq query --project_id=$(GCP_PROJECT_ID) --location=$(GCP_LOCATION) --use_legacy_sql=false --dry_run \
		'select province, sum(deaths_civilians) from `$(GCP_PROJECT_ID).marts.fact_violence_events` where date_start between "2024-01-01" and "2024-12-31" group by province'

down: ## Arrête Kestra et Postgres (les données restent dans les volumes Docker)
	docker compose down

destroy: check-env ## Supprime TOUTES les ressources cloud créées par Terraform (demande confirmation)
	$(TF) destroy $(TF_VARS)

# --- Plan B : BigQuery Sandbox (sans carte bancaire, donc sans Cloud Storage) ---------------
infra-sandbox: check-env ## Plan B : crée seulement les datasets BigQuery (pas de bucket)
	$(TF) init -input=false
	$(TF) apply $(TF_VARS) -var="create_bucket=false" -var="bucket_name=inutilise"

ingest-sandbox: check-env ## Plan B : ingestion locale puis chargement direct dans raw.ged_events
	$(VENV_BIN)/python orchestration/scripts/ingest_ged.py --ged-version $(GED_VERSION) \
		--no-upload --load-bigquery --output-dir data/bronze

clean: ## Supprime les fichiers produits en local (data/, target/ de dbt)
	rm -rf data dbt/target dbt/dbt_packages dbt/logs .pytest_cache
