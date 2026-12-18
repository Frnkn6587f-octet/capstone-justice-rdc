# Violences contre les civils en RDC : des données au service de la justice transitionnelle

**Capstone Big Data & Data Engineering · Master Big Data Analytics, UPC 2026 · Groupe 6 (Justice)**
Joseph Loukounyi · Benny Saleh · David Debuze

| Livrable | Lien |
|---|---|
| Dashboard public (Looker Studio) | `<à compléter>` |
| Vidéo de démonstration (5 à 10 min) | `<à compléter>` |
| Guide de lancement pas à pas | [docs/GUIDE_LANCEMENT.md](docs/GUIDE_LANCEMENT.md) |

---

## 1. Problème métier

**Question :** où, quand et par qui les civils sont-ils le plus touchés à l'Est de la RDC (Ituri, Nord-Kivu, Sud-Kivu…),
et quels territoires faut-il prioriser pour les enquêtes, les audiences foraines et les réparations aux victimes
(par exemple pour le FONAREV, le Fonds national de réparation des victimes) ?

La plateforme rassemble chaque mois les événements de violence organisée, les nettoie, les modélise en étoile et les
présente dans un tableau de bord public. Elle aide à **prioriser** ; elle ne constitue pas une preuve judiciaire.

### Indicateurs (KPIs)

| KPI | Numérateur / dénominateur | À quoi il sert |
|---|---|---|
| Victimes civiles | somme de `deaths_civilians` par mois et par province | voir où et quand frappent les violences |
| Part des violences unilatérales | événements de type 3 / total des événements × 100 | mesurer le ciblage délibéré des civils |
| Acteurs les plus meurtriers | somme de `deaths_civilians` par `side_a` (type 3) | orienter les enquêtes |
| Récurrence d'un territoire | mois avec au moins 1 événement sur les 12 derniers / 12 | prioriser les audiences foraines |
| Taux d'incertitude | événements avec `date_prec > 1` ou `where_prec ≥ 4` / total × 100 | juger la fiabilité (véracité) |

### Limites

UCDP ne compte que les **événements mortels** de violence organisée (au moins un mort). Les violences sexuelles non
mortelles, les déplacements de population et les dossiers des tribunaux n'y figurent pas. Attribuer des victimes civiles
à `side_a` n'a de sens que pour la violence unilatérale (type 3).

## 2. Données

**UCDP Georeferenced Event Dataset (GED), version 26.1** (Uppsala Conflict Data Program) : événements de violence organisée
dans le monde du 1er janvier 1989 au 31 décembre 2025, gratuits et sans inscription.
Fichier : `https://ucdp.uu.se/downloads/ged/ged261-csv.zip` · page : https://ucdp.uu.se/downloads/ ·
dictionnaire des colonnes utilisées : [docs/dictionnaire_donnees.md](docs/dictionnaire_donnees.md).

Pourquoi c'est du Big Data (les 5 V) :
- **Volume** : la couche Bronze garde le fichier **mondial** complet (des centaines de milliers d'événements) ; le filtre RDC (`country_id = 490`) n'est fait que dans dbt.
- **Vélocité** : UCDP publie aussi des versions « Candidate » mensuelles ; le flow est planifié chaque mois et accepte une version en entrée (ex. `26.0.10`).
- **Variété** : tableaux, coordonnées GPS, textes des sources de presse.
- **Véracité** : trois estimations du bilan (basse, meilleure, haute) et des indicateurs de précision de la date et du lieu, contrôlés à l'ingestion et par dbt.
- **Valeur** : une décision vérifiable, savoir où envoyer en priorité enquêteurs et audiences foraines.

## 3. Architecture

![Architecture](docs/architecture.png)

```mermaid
flowchart LR
    ucdp[(UCDP GED<br/>CSV mondial)] -->|ingest_ged.py<br/>contrôles qualité| pq[Parquet snappy<br/>gs://bucket/bronze/ucdp_ged/version=v/]
    pq -->|LoadFromGcs<br/>WRITE_TRUNCATE| raw[(BigQuery<br/>raw.ged_events)]
    raw -->|dbt build| stg[staging<br/>stg_ged_events]
    stg --> marts[marts<br/>étoile + marts KPI]
    marts --> ls[Looker Studio<br/>lien public]
    marts -.->|BigQuery ML| fc[prévision 6 mois]
    subgraph Kestra [Kestra : flow mensuel ingest_ucdp_ged → transform_dbt]
      pq
      raw
      stg
      marts
    end
    tf[Terraform<br/>bucket, datasets, IAM] -.-> pq
    tf -.-> raw
```

| Couche du guide | Outil | Pourquoi |
|---|---|---|
| 1. IaC et conteneurs | Terraform + Docker Compose | Tout l'environnement se recrée depuis le dépôt, sans clic |
| 2. Orchestration | Kestra (flows YAML) | Cité en premier dans le guide, déclaratif, retries et planification intégrés |
| 3. Data Lake | Google Cloud Storage, Parquet (snappy) | Format colonnaire compressé, lu directement par BigQuery |
| 4. Data Warehouse | BigQuery | Quota gratuit généreux, partitionnement et clustering natifs, BigQuery ML |
| 5. Transformations | dbt Core (`dbt-bigquery`) | Modélisation en étoile, tests et lineage automatiques |
| 6. Restitution | Looker Studio | Gratuit, connecté à BigQuery, lien public sans serveur |

**Batch et non streaming** : UCDP publie par versions (annuelle et mensuelles) ; un flux temps réel n'apporterait rien.

### Arborescence

```
├── .github/workflows/ci.yml    # CI : pytest, terraform fmt/validate, dbt parse + build sur échantillon, compose config
├── config/                     # où vit la configuration (voir config/README.md)
├── dashboard/                  # plan du dashboard Looker Studio, requêtes des constats
├── dbt/                        # projet dbt complet (staging, marts, tests, macros, seeds, analyses)
├── docs/                       # architecture, dictionnaire de données, guide de lancement, lineage, captures
├── orchestration/
│   ├── Dockerfile              # image Kestra + Python (ingestion) + dbt
│   ├── flows/                  # ingest_ucdp_ged.yml, transform_dbt.yml
│   └── scripts/                # ingest_ged.py (ingestion), run_flow.py (lancer un flow depuis make)
├── terraform/                  # main.tf, variables.tf, outputs.tf, versions.tf
├── tests/                      # tests pytest
├── .env.example                # noms des variables, sans aucun secret
├── docker-compose.yml          # Kestra + Postgres
└── Makefile                    # make help
```

## 4. Reproduire le projet

Le guide détaillé (installation des outils sur Mac, compte Google Cloud, captures, vidéo) est dans
[docs/GUIDE_LANCEMENT.md](docs/GUIDE_LANCEMENT.md). En bref :

**Prérequis :** un projet Google Cloud avec facturation activée (essai gratuit), `gcloud`, `terraform` ≥ 1.5,
Docker Desktop (4 Go de mémoire au moins), Python 3.11 ou plus, `make`.

```bash
git clone <url-du-depot> && cd <dossier>
cp .env.example .env                      # remplir GCP_PROJECT_ID, GCS_BUCKET, KESTRA_USER, KESTRA_PASSWORD, POSTGRES_PASSWORD
cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # facultatif : comptes des autres membres

gcloud auth login
gcloud auth application-default login     # Terraform et dbt (cible dev) utilisent ce compte
gcloud config set project <GCP_PROJECT_ID>

make setup     # environnement Python local (.venv)
make test      # tests pytest, sans cloud
make infra     # Terraform : bucket GCS, datasets raw/staging/marts, compte de service, IAM (taper « yes »)
make key       # clé JSON du compte de service dans secrets/ (jamais commitée)
make up        # Kestra + Postgres sur http://localhost:8080
make ingest    # flow complet : UCDP → Parquet GCS → raw.ged_events → dbt build (+ BigQuery ML)
```

Ensuite : `make dbt-docs` (lineage), `make proof` (octets traités), puis le dashboard ([dashboard/README.md](dashboard/README.md)).
`make all` enchaîne `infra`, `key`, `up` et `ingest`. `make down` arrête Kestra ; `make destroy` supprime les ressources cloud.

## 5. Détail des couches

### 5.1 Infrastructure as Code (Terraform, Docker Compose)

`terraform/main.tf` crée, sans aucun clic :
- les API nécessaires (BigQuery, Cloud Storage, IAM, Resource Manager) ;
- le bucket du Data Lake (accès uniforme, accès public bloqué) et le préfixe `bronze/` ;
- les datasets BigQuery `raw`, `staging`, `marts` dans le même emplacement (`GCP_LOCATION`) ;
- le compte de service `kestra-dbt` avec BigQuery Data Editor et Job User sur le projet, et Storage Object Admin **sur le bucket seulement** (moindre privilège) ;
- l'accès BigQuery et la lecture du bucket pour les autres membres (`team_members`).

La clé JSON du compte de service est créée par `make key` (gcloud), **hors de Terraform**, pour qu'elle n'apparaisse jamais
dans `terraform.tfstate`. L'état Terraform reste local et ignoré par Git.

`docker-compose.yml` lance Kestra et sa base Postgres. L'image Kestra est étendue (`orchestration/Dockerfile`) avec un
environnement Python contenant les dépendances du script d'ingestion et `dbt-bigquery` : les flows n'ont besoin de rien
d'autre que Docker. Le dépôt est monté en lecture seule et les flows de `orchestration/flows/` sont chargés au démarrage.

### 5.2 Ingestion et orchestration (Kestra)

**`ingest_ucdp_ged`** (un seul flow de bout en bout) :

| Tâche | Ce qu'elle fait |
|---|---|
| `ingest_to_lake` | lance `ingest_ged.py` : téléchargement, contrat de schéma, typage, contrôles qualité, Parquet, envoi vers GCS |
| `load_raw_table` | charge le Parquet dans `raw.ged_events` en **remplaçant** la table (`WRITE_TRUNCATE`) |
| `check_raw_table` + `fail_if_duplicates` | vérifie qu'il y a autant de lignes que d'`id` distincts, sinon le flow échoue |
| `log_summary` | affiche les lignes publiées et rejetées |
| `transform` | appelle le flow `transform_dbt` et attend son résultat |

**`transform_dbt`** : copie du projet dbt dans un dossier de travail, `dbt deps`, `dbt build` (tous les modèles et tous
les tests), BigQuery ML (`train_arima_forecast`), puis `dbt docs generate --static` (page HTML du lineage dans les *Outputs*).

- **Idempotence** : une version écrit toujours au même chemin `gs://<bucket>/bronze/ucdp_ged/version=<v>/ged_events.parquet`,
  et la table brute est remplacée. Relancer deux fois donne exactement le même résultat, sans doublon. Les deux flows ont
  `concurrency: limit 1` pour que deux exécutions n'écrivent jamais en même temps.
- **Retries** : 3 tentatives avec délai croissant (1 min, puis jusqu'à 10 min) sur les étapes réseau (téléchargement, chargement, `dbt deps`).
- **Planification** : le 1er de chaque mois à 6 h (heure de Kinshasa) ; l'entrée `ged_version` permet de relancer une version précise.
- **Reprise après échec** : depuis l'interface Kestra, *Restart* relance l'exécution à partir de la tâche en échec.

**Script `orchestration/scripts/ingest_ged.py`** : lit le CSV par morceaux de 100 000 lignes (mémoire limitée),
vérifie le contrat de schéma (34 colonnes obligatoires), convertit les types avec `pd.to_numeric(..., errors="coerce")`
et `pd.to_datetime(..., errors="coerce")`, applique les règles de qualité (doublons d'`id`, bilans négatifs, `low ≤ best ≤ high`,
`best` = somme des bilans, coordonnées, type de violence, dates), écrit les lignes rejetées avec leur motif dans
`rejected_rows.csv`, ajoute `_ingested_at` et `_ged_version`, écrit un Parquet **snappy** au schéma fixe et l'envoie vers GCS
avec un `quality_report.json`. Au-delà de 5 % de lignes rejetées, rien n'est publié.

### 5.3 Data Lake

Couche Bronze dans Cloud Storage : un dossier par version (`version=26.1/`), contenant le Parquet, les lignes rejetées et le
rapport qualité. Parquet plutôt que CSV : format colonnaire (BigQuery ne lit que les colonnes utiles), compressé, et typé
(les dates restent des dates).


### 5.4 Data Warehouse et transformations (BigQuery + dbt)

#### Du brut à l'étoile

```mermaid
flowchart LR
    raw[(raw.ged_events<br/>UCDP GED monde)] --> stg[stg_ged_events<br/>vue, RDC seulement]
    seed[[seed violence_types]] --> dvt[dim_violence_type]
    stg --> dd[dim_date]
    stg --> dl[dim_location]
    stg --> da[dim_actor]
    stg --> f[fact_violence_events<br/>partitionnée + clusterisée]
    f --> m1[mart_monthly_province]
    f --> m2[mart_actor_ranking]
    f --> m3[mart_territory_recurrence]
    f --> ml[ml_monthly_civilian_deaths] --> arima{{BigQuery ML ARIMA_PLUS}} --> fc[mart_forecast_civilian_deaths]
    dd & dl & da & dvt --> m1 & m2 & m3
```

| Dataset BigQuery | Contenu | Matérialisation |
|---|---|---|
| `raw` | `ged_events` : fichier GED mondial, chargé par Kestra | table (hors dbt) |
| `staging` | `stg_ged_events`, seed `violence_types` | vue / table |
| `marts` | dimensions, fait, marts du dashboard, modèle ML | tables |

#### Schéma en étoile

```mermaid
erDiagram
    fact_violence_events }o--|| dim_date : date_key
    fact_violence_events }o--|| dim_location : location_key
    fact_violence_events }o--|| dim_actor : "actor_a_key (auteur)"
    fact_violence_events }o--|| dim_actor : "actor_b_key (cible)"
    fact_violence_events }o--|| dim_violence_type : violence_type_key
```

| Table | Grain (une ligne =) | Colonnes principales |
|---|---|---|
| `fact_violence_events` | un événement | `event_id`, 5 clés, `date_start`, `province`, `type_of_violence`, `side_a`, `deaths_civilians`, `deaths_a`, `deaths_b`, `deaths_unknown`, `best`, `low`, `high`, `date_prec`, `where_prec`, `est_incertain` |
| `dim_date` | un jour (1989 → 2027) | `date_key` (AAAAMMJJ), `date_jour`, `annee`, `trimestre`, `mois_num`, `nom_mois`, `mois` |
| `dim_location` | un lieu géocodé | `location_key`, `province`, `territoire`, `lieu_nom`, `latitude`, `longitude`, `where_prec` |
| `dim_actor` | un acteur UCDP | `actor_key`, `ucdp_actor_id`, `nom_acteur`, `type_acteur` (État, groupe armé, civils) |
| `dim_violence_type` | un type (seed) | `violence_type_key`, `type_of_violence` (1, 2, 3), `libelle` |

Les clés de substitution sont des empreintes MD5 calculées avec `dbt_utils.generate_surrogate_key`, une seule fois
dans `stg_ged_events`, pour que le fait et les dimensions utilisent exactement la même formule. Pour la date,
on garde la clé lisible AAAAMMJJ, usage classique pour une dimension calendrier.

#### Nettoyage (stg_ged_events)

1. Typage avec `safe_cast` (une valeur illisible devient NULL au lieu de faire échouer le pipeline).
2. Filtre RDC : `country_id = 490` (code Gleditsch-Ward). La couche Bronze garde le monde entier.
3. Doublons : pour chaque `id`, on garde la ligne ingérée en dernier (`row_number()` sur `_ingested_at`).
4. Précision : `date_precise` (`date_prec = 1`), `lieu_precis` (`where_prec <= 3`), `est_incertain` (`date_prec > 1` ou `where_prec >= 4`).
5. Noms : suffixes anglais « province » et « territory » retirés (`Nord-Kivu province` → `Nord-Kivu`).

#### Optimisation BigQuery

| Choix | Réglage | Justification |
|---|---|---|
| Partitionnement | par **mois** sur `date_start` | ~450 mois de 1989 à aujourd'hui. Par jour, on dépasserait la limite de 10 000 partitions et on aurait des partitions minuscules. Le dashboard filtre par période : BigQuery ne lit que les mois demandés. |
| Clustering | `province`, `type_of_violence`, `side_a` | Ce sont les trois filtres du dashboard. Dans chaque partition, les lignes sont triées sur ces colonnes, donc un filtre lit moins de blocs. |
| Colonnes lues | le staging ne garde pas les longs textes de sources | BigQuery est colonnaire : il facture les colonnes lues. |

Preuve (octets traités, estimation BigQuery) — *à compléter avec les captures `docs/bytes_*.png`* :

| Requête | Octets traités |
|---|---|
| A. victimes par province, sans filtre de période | … |
| B. même requête, `date_start` en 2024 | … |

Les requêtes sont dans `dbt/analyses/preuve_optimisation.sql`. Le gain du clustering ne se voit pas dans l'estimation ;
il apparaît dans les « octets facturés » après exécution.

#### Qualité des données (dbt test)

- `unique` et `not_null` sur toutes les clés, `relationships` entre le fait et chaque dimension ;
- `accepted_values` : `type_of_violence` ∈ {1, 2, 3}, `date_prec` ∈ 1..5, `where_prec` ∈ 1..7 ;
- vraisemblance des coordonnées (avertissement si hors de la RDC) ;
- tests personnalisés (`dbt/tests/`) : `low <= best <= high` et `best = deaths_a + deaths_b + deaths_civilians + deaths_unknown` (règle du codebook UCDP) ;
- unicité du grain de chaque mart (`dbt_utils.unique_combination_of_columns`).

`dbt build` lance modèles et tests dans l'ordre du lineage : un test en échec bloque les modèles qui en dépendent.

Lineage généré par `dbt docs` (`make dbt-docs`) :

![Lineage dbt](docs/lineage.png)

#### Tables pour le dashboard

| Mart | Grain | Colonnes |
|---|---|---|
| `mart_monthly_province` | mois × province × type | `mois`, `annee`, `province`, `type_of_violence`, `type_violence`, `nb_evenements`, `nb_evenements_unilateraux`, `nb_evenements_incertains`, `victimes_civiles`, `victimes_total_best`, `victimes_total_low`, `victimes_total_high` |
| `mart_actor_ranking` | mois × province × acteur × type | `mois`, `annee`, `province`, `type_of_violence`, `actor_key`, `acteur`, `type_acteur`, `nb_evenements`, `victimes_civiles`, `victimes_total_best`, `rang_global_unilateral` |
| `mart_territory_recurrence` | territoire | `province`, `territoire`, `mois_reference`, `nb_mois_actifs_12m`, `taux_recurrence_12m_pct`, `est_zone_recurrente`, `nb_evenements_12m`, `victimes_civiles_12m`, `nb_mois_actifs_total`, `nb_evenements_total`, `victimes_civiles_total`, `premier_mois_actif`, `dernier_mois_actif`, `latitude`, `longitude`, `rang_priorite` |
| `mart_forecast_civilian_deaths` (bonus) | mois × province | `mois`, `province`, `type_valeur` (réel / prévision), `victimes_civiles`, `borne_basse_90`, `borne_haute_90` |

Les marts donnent des comptes, pas des pourcentages : le dashboard calcule
part des violences unilatérales = `SUM(nb_evenements_unilateraux) / SUM(nb_evenements)` et
taux d'incertitude = `SUM(nb_evenements_incertains) / SUM(nb_evenements)`, ce qui reste juste après filtrage.

#### Bonus : prévision BigQuery ML

`dbt run-operation train_arima_forecast` entraîne un modèle `ARIMA_PLUS` (une série par province, pour les
6 provinces les plus touchées depuis 2010) sur la série mensuelle complète `ml_monthly_civilian_deaths`
(un mois sans événement compte 0), puis écrit 6 mois de prévision avec un intervalle de confiance à 90 %.
`dbt/analyses/evaluation_arima.sql` affiche le modèle choisi pour chaque province.

#### Lancer cette partie

```bash
cd dbt
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp profiles.yml.example profiles.yml          # ne pas commiter profiles.yml
export GCP_PROJECT_ID=<id-du-projet> GCP_LOCATION=<région des datasets>
gcloud auth application-default login         # ou DBT_TARGET=prod + GOOGLE_APPLICATION_CREDENTIALS
dbt deps
dbt build --profiles-dir .
dbt run-operation train_arima_forecast --profiles-dir .
dbt docs generate --profiles-dir . && dbt docs serve --profiles-dir .
```

Sans cloud : `DBT_TARGET=local dbt build --profiles-dir .` lance tout sur l'échantillon fictif `sample_data/` avec DuckDB.

#### Limites

UCDP ne compte que les événements mortels de violence organisée (au moins un mort). Les violences sexuelles non
mortelles, les déplacements et les dossiers judiciaires n'y sont pas. L'outil aide à prioriser ; il ne constitue
pas une preuve judiciaire. Attribuer des morts civils à `side_a` n'a de sens que pour la violence unilatérale (type 3).

### 5.5 Dashboard (Looker Studio)

Une page branchée sur les marts : 4 indicateurs chiffrés, une courbe mensuelle des victimes civiles (tuile temporelle),
les victimes par province et le top 10 des acteurs (tuiles catégorielles), une carte à bulles des territoires,
le tableau des territoires à prioriser, et des filtres période / province / type de violence.
Plan et construction clic par clic : [dashboard/README.md](dashboard/README.md).

![Dashboard](docs/dashboard.png)

### 5.6 Constats

> À compléter avec les chiffres réels (requêtes dans [dashboard/insights_queries.sql](dashboard/insights_queries.sql)).

1. …
2. …
3. …

## 6. Qualité, tests et CI

| Niveau | Outil | Ce qui est vérifié |
|---|---|---|
| Ingestion | `pytest` (`tests/test_ingest.py`) | un doublon, un bilan négatif et une date invalide sont rejetés ; types du Parquet ; idempotence ; zip ; contrat de schéma |
| Orchestration | `pytest` (`tests/test_flows.py`) | retries, `WRITE_TRUNCATE`, planification mensuelle, appel de dbt |
| Entrepôt | `dbt build` | `unique`, `not_null`, `relationships`, `accepted_values`, tests de véracité personnalisés |
| CI | GitHub Actions (`.github/workflows/ci.yml`) | pytest, `terraform fmt -check`, `terraform validate`, `dbt parse`, `dbt build` sur l'échantillon fictif (DuckDB), `docker compose config` |

Lancer en local : `make test`, `make test-dbt`, `make lint`.

## 7. Sécurité

- Aucun secret dans Git : `.env`, `secrets/`, `*.json`, `*.tfstate`, `*.tfvars` sont ignorés ; `.env.example` ne contient que des noms.
- La clé du compte de service est créée hors de Terraform et montée en lecture seule dans Kestra.
- Le bucket n'est jamais public ; le compte de service n'a que les rôles nécessaires.
- Vérification avant l'envoi : `git log -p | grep -i private_key` ne renvoie rien.

## 8. Bonus

- **Makefile** : tout le cycle de vie (`make help`).
- **Tests pytest** et **CI GitHub Actions**.
- **BigQuery ML** : prévision `ARIMA_PLUS` des victimes civiles mensuelles par province sur 6 mois.

## 9. Suites possibles

- Ajouter chaque mois les versions « Candidate » dans une table séparée, puis les fusionner dans dbt.
- Croiser avec ACLED (plus détaillé, compte requis) ou avec les données des juridictions.
- État Terraform partagé dans un bucket (backend `gcs`) pour le travail en équipe.

## 10. Équipe

| Membre | Rôle | Couches |
|---|---|---|
| Joseph Loukounyi | Ingénieur plateforme, coordinateur | IaC, Docker, orchestration, reproductibilité |
| Benny Saleh | Analytics engineer | Data Warehouse, dbt, BigQuery ML |
| David Debuze | Ingénieur données et BI | script d'ingestion, Data Lake, dashboard, CI |

## 11. Sources et outils

> **À adapter par l'équipe** : gardez cette section fidèle à ce que vous avez réellement utilisé, et à la règle décidée
> ensemble. Le guide applique une tolérance zéro au plagiat : tout ce qui n'est pas de vous doit être cité ici.

**Données**
- UCDP Georeferenced Event Dataset (GED) version 26.1, Uppsala Conflict Data Program, https://ucdp.uu.se/downloads/
- Sundberg, Ralph et Erik Melander (2013), « Introducing the UCDP Georeferenced Event Dataset », *Journal of Peace Research* 50(4) : 523-532.
- Högbladh, Stina (2026), *UCDP GED Codebook version 26.1*, Department of Peace and Conflict Research, Uppsala University.

**Outils et documentation**
- Terraform et le fournisseur Google (HashiCorp) : https://registry.terraform.io/providers/hashicorp/google
- Kestra (Kestra Technologies) : https://kestra.io/docs ; le `docker-compose.yml` s'inspire du fichier officiel du dépôt https://github.com/kestra-io/kestra
- dbt Core, dbt-bigquery et `dbt_utils` (dbt Labs) : https://docs.getdbt.com
- Google Cloud : documentation BigQuery (tables partitionnées, clustering, `ARIMA_PLUS`), Cloud Storage, Looker Studio
- pandas, pyarrow, google-cloud-storage, google-cloud-bigquery, pytest
- Projet exemple du cours (structure seulement ; aucun code ni donnée NYC Taxi réutilisés)

**Aide à l'écriture du code**
- Une partie du code et de la documentation a été rédigée avec l'aide de l'assistant IA Claude (Anthropic), puis relue,
  testée et expliquée par les membres du groupe. *(À formuler selon ce que le groupe a décidé.)*
