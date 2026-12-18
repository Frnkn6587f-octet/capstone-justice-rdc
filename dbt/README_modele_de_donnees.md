## Modèle de données (couches 4 et 5 : BigQuery + dbt)

> Section à coller dans le `README.md` principal. Responsable : Benny Saleh.

### Du brut à l'étoile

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

### Schéma en étoile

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

### Nettoyage (stg_ged_events)

1. Typage avec `safe_cast` (une valeur illisible devient NULL au lieu de faire échouer le pipeline).
2. Filtre RDC : `country_id = 490` (code Gleditsch-Ward). La couche Bronze garde le monde entier.
3. Doublons : pour chaque `id`, on garde la ligne ingérée en dernier (`row_number()` sur `_ingested_at`).
4. Précision : `date_precise` (`date_prec = 1`), `lieu_precis` (`where_prec <= 3`), `est_incertain` (`date_prec > 1` ou `where_prec >= 4`).
5. Noms : suffixes anglais « province » et « territory » retirés (`Nord-Kivu province` → `Nord-Kivu`).

### Optimisation BigQuery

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

### Qualité des données (dbt test)

- `unique` et `not_null` sur toutes les clés, `relationships` entre le fait et chaque dimension ;
- `accepted_values` : `type_of_violence` ∈ {1, 2, 3}, `date_prec` ∈ 1..5, `where_prec` ∈ 1..7 ;
- vraisemblance des coordonnées (avertissement si hors de la RDC) ;
- tests personnalisés (`dbt/tests/`) : `low <= best <= high` et `best = deaths_a + deaths_b + deaths_civilians + deaths_unknown` (règle du codebook UCDP) ;
- unicité du grain de chaque mart (`dbt_utils.unique_combination_of_columns`).

`dbt build` lance modèles et tests dans l'ordre du lineage : un test en échec bloque les modèles qui en dépendent.

### Tables pour le dashboard

| Mart | Grain | Colonnes |
|---|---|---|
| `mart_monthly_province` | mois × province × type | `mois`, `annee`, `province`, `type_of_violence`, `type_violence`, `nb_evenements`, `nb_evenements_unilateraux`, `nb_evenements_incertains`, `victimes_civiles`, `victimes_total_best`, `victimes_total_low`, `victimes_total_high` |
| `mart_actor_ranking` | mois × province × acteur × type | `mois`, `annee`, `province`, `type_of_violence`, `actor_key`, `acteur`, `type_acteur`, `nb_evenements`, `victimes_civiles`, `victimes_total_best`, `rang_global_unilateral` |
| `mart_territory_recurrence` | territoire | `province`, `territoire`, `mois_reference`, `nb_mois_actifs_12m`, `taux_recurrence_12m_pct`, `est_zone_recurrente`, `nb_evenements_12m`, `victimes_civiles_12m`, `nb_mois_actifs_total`, `nb_evenements_total`, `victimes_civiles_total`, `premier_mois_actif`, `dernier_mois_actif`, `latitude`, `longitude`, `rang_priorite` |
| `mart_forecast_civilian_deaths` (bonus) | mois × province | `mois`, `province`, `type_valeur` (réel / prévision), `victimes_civiles`, `borne_basse_90`, `borne_haute_90` |

Les marts donnent des comptes, pas des pourcentages : le dashboard calcule
part des violences unilatérales = `SUM(nb_evenements_unilateraux) / SUM(nb_evenements)` et
taux d'incertitude = `SUM(nb_evenements_incertains) / SUM(nb_evenements)`, ce qui reste juste après filtrage.

### Bonus : prévision BigQuery ML

`dbt run-operation train_arima_forecast` entraîne un modèle `ARIMA_PLUS` (une série par province, pour les
6 provinces les plus touchées depuis 2010) sur la série mensuelle complète `ml_monthly_civilian_deaths`
(un mois sans événement compte 0), puis écrit 6 mois de prévision avec un intervalle de confiance à 90 %.
`dbt/analyses/evaluation_arima.sql` affiche le modèle choisi pour chaque province.

### Lancer cette partie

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

### Limites

UCDP ne compte que les événements mortels de violence organisée (au moins un mort). Les violences sexuelles non
mortelles, les déplacements et les dossiers judiciaires n'y sont pas. L'outil aide à prioriser ; il ne constitue
pas une preuve judiciaire. Attribuer des morts civils à `side_a` n'a de sens que pour la violence unilatérale (type 3).

### Sources et outils (couche dbt)

- Données : UCDP Georeferenced Event Dataset (GED), Uppsala Conflict Data Program. Sundberg, Ralph et Erik Melander (2013),
  « Introducing the UCDP Georeferenced Event Dataset », *Journal of Peace Research* 50(4). Citer aussi l'article
  annuel indiqué par UCDP pour la version utilisée. Codebook : https://ucdp.uu.se/downloads/
- dbt Core et dbt-bigquery (dbt Labs) : https://docs.getdbt.com ; paquet `dbt_utils` (dbt Labs).
- BigQuery : documentation Google Cloud sur les tables partitionnées, le clustering et `ARIMA_PLUS`.
- Le code de la couche dbt a été écrit avec l'aide de l'assistant IA Claude (Anthropic), puis relu, testé et expliqué par Benny Saleh.
