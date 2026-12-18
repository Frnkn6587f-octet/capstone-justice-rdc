{#
  fact_violence_events : table de faits, grain = un événement.

  Partitionnement par MOIS sur date_start :
    - les données couvrent 1989 à aujourd'hui, soit environ 450 mois ;
      un partitionnement par jour donnerait plus de 13 000 partitions minuscules,
      au-delà de la limite de 10 000 partitions par table de BigQuery ;
    - le dashboard filtre par période : BigQuery ne lit alors que les mois demandés.

  Clustering sur province (adm_1 nettoyé), type_of_violence, side_a :
    - ce sont les trois filtres du dashboard (province, type, acteur) ;
    - à l'intérieur de chaque partition, les lignes sont triées sur ces colonnes,
      donc un filtre sur une province ne lit que les blocs de cette province.
#}

{# Partitionnement et clustering sont propres à BigQuery : la cible locale DuckDB les ignore. #}
{{ config(
    materialized='table',
    partition_by=({
        'field': 'date_start',
        'data_type': 'date',
        'granularity': 'month'
    } if target.type == 'bigquery' and env_var('DBT_PARTITION', 'true') == 'true' else none),
    cluster_by=(['province', 'type_of_violence', 'side_a'] if target.type == 'bigquery' else none)
) }}

select
    -- identifiant et clés étrangères vers les dimensions
    event_id,
    date_key,
    location_key,
    actor_a_key,
    actor_b_key,
    violence_type_key,

    -- colonnes gardées dans le fait pour le partitionnement et le clustering
    date_start,
    date_end,
    province,
    type_of_violence,
    side_a,

    -- mesures (bilans)
    deaths_civilians,
    deaths_a,
    deaths_b,
    deaths_unknown,
    best,
    low,
    high,

    -- qualité de l'information (véracité)
    date_prec,
    where_prec,
    date_precise,
    lieu_precis,
    est_incertain,
    number_of_sources,

    -- contexte (dimensions « dégénérées » : pas de table dédiée)
    conflict_id,
    conflict_name,
    dyad_id,
    dyad_name,
    ged_version

from {{ ref('stg_ged_events') }}
