# Dictionnaire de données : UCDP GED (colonnes utilisées)

Source : UCDP Georeferenced Event Dataset (GED), version **26.1** (événements du 1er janvier 1989 au 31 décembre 2025),
Uppsala Conflict Data Program. Fichier : `https://ucdp.uu.se/downloads/ged/ged261-csv.zip` (CSV mondial, une ligne = un événement).
Définitions résumées du codebook officiel (Högbladh, *UCDP GED Codebook version 26.1*, 2026).

> Un **événement** UCDP est un incident où la violence organisée a fait **au moins un mort**, à un lieu et une date donnés.

> **À compléter par l'équipe** après le premier téléchargement : taille du zip, taille du CSV, nombre de lignes
> (le flow Kestra les affiche dans `quality_report.json`, onglet *Outputs* de la tâche `ingest_to_lake`).

| # | Colonne (table brute) | Type Parquet / BigQuery | Signification | Exemple (fictif) |
|---|---|---|---|---|
| 1 | `id` | INT64 | Identifiant unique et stable de l'événement. Clé de déduplication. | `900018` |
| 2 | `type_of_violence` | INT64 | 1 = conflit impliquant un État, 2 = conflit entre groupes non étatiques, 3 = violence unilatérale contre des civils. | `3` |
| 3 | `side_a` | STRING | Acteur A. Pour le type 3, c'est l'**auteur** des violences. | `Groupe armé fictif A` |
| 4 | `side_a_new_id` | INT64 | Identifiant UCDP stable de l'acteur A (clé de `dim_actor`). | `201` |
| 5 | `side_b` | STRING | Acteur B. Pour le type 3, toujours `Civilians`. | `Civilians` |
| 6 | `adm_1` | STRING | Province (1er niveau administratif). Nettoyé en `province` dans dbt. | `Ituri province` |
| 7 | `adm_2` | STRING | Territoire (2e niveau). Vide si UCDP ne connaît que la province. | `Djugu territory` |
| 8 | `latitude` | FLOAT64 | Latitude du lieu (degrés décimaux, WGS84). | `1.80` |
| 9 | `longitude` | FLOAT64 | Longitude du lieu. | `30.10` |
| 10 | `where_prec` | INT64 | Précision du lieu, de 1 (lieu exact) à 7 (pays ou eaux internationales). ≥ 4 = lieu incertain. | `2` |
| 11 | `date_start` | DATE | Date la plus ancienne possible de l'événement. Colonne de partitionnement de la table de faits. | `2024-03-15` |
| 12 | `date_end` | DATE | Date la plus récente possible. | `2024-03-15` |
| 13 | `date_prec` | INT64 | Précision de la date, de 1 (jour exact) à 5 (plus d'un mois). > 1 = date incertaine. | `1` |
| 14 | `deaths_civilians` | INT64 | Civils tués (meilleure estimation). Base du KPI principal. | `5` |
| 15 | `deaths_a`, `deaths_b`, `deaths_unknown` | INT64 | Morts du côté A, du côté B, et morts dont le statut est inconnu. | `0`, `0`, `1` |
| 16 | `best`, `low`, `high` | INT64 | Bilan total : meilleure estimation, basse et haute. Règles : `low ≤ best ≤ high` et `best = deaths_a + deaths_b + deaths_civilians + deaths_unknown`. | `6`, `6`, `8` |
| 17 | `country_id` | INT64 | Code Gleditsch-Ward du pays. **490 = RDC** (filtre appliqué dans dbt). | `490` |

### Colonnes techniques ajoutées par le script d'ingestion

| Colonne | Type | Rôle |
|---|---|---|
| `_ingested_at` | TIMESTAMP (UTC) | Moment de l'ingestion. En cas de doublon d'`id`, dbt garde la ligne la plus récente. |
| `_ged_version` | STRING | Version UCDP chargée (ex. `26.1`), pour savoir d'où vient chaque ligne. |

### Les autres colonnes

Le fichier compte environ 50 colonnes ; elles sont toutes gardées dans la couche Bronze (Parquet) et dans `raw.ged_events`,
en texte quand elles ne servent pas au modèle (par exemple les textes des sources de presse `source_article`, `source_headline`,
`source_original`, ou la géométrie `geom_wkt`). Le modèle dbt `stg_ged_events` ne garde que celles dont il a besoin.

### Règles de qualité appliquées à l'ingestion

| Règle | Motif de rejet (`rejected_rows.csv`) |
|---|---|
| Colonnes obligatoires présentes (contrat de schéma) | le script s'arrête : aucun fichier publié |
| `id` présent et unique | `id_manquant`, `doublon_id` |
| Nombres et dates lisibles | `valeur_illisible:<colonne>`, `valeur_non_entiere:<colonne>`, `date_invalide:<colonne>` |
| Bilans positifs | `bilan_negatif` |
| `low ≤ best ≤ high` | `bilan_low_best_high` |
| `best` = somme des 4 bilans | `bilan_somme_differente_de_best` |
| Coordonnées plausibles (−90…90, −180…180) | `coordonnees_invalides` |
| `type_of_violence` ∈ {1, 2, 3} | `type_violence_invalide` |
| `date_end` ≥ `date_start` | `date_fin_avant_debut` |

Si plus de 5 % des lignes sont rejetées, le script échoue et rien n'est publié (seuil réglable avec `MAX_REJECT_RATIO`).
