-- Preuve de l'optimisation (partitionnement + clustering) de fact_violence_events.
-- Compiler avec « dbt compile », puis lancer chaque requête dans la console BigQuery
-- et noter « Cette requête traitera X octets » (estimation affichée avant exécution),
-- ou en ligne de commande avec : bq query --use_legacy_sql=false --dry_run '<requête>'
--
-- On compare des requêtes qui lisent les mêmes colonnes ; seule la clause WHERE change.

-- A. SANS filtre de période : BigQuery lit toutes les partitions (1989 -> fin des données)
select province, sum(deaths_civilians) as victimes_civiles
from {{ ref('fact_violence_events') }}
group by province;

-- B. AVEC filtre sur date_start (colonne de partition) : BigQuery ne lit que les mois de 2024
select province, sum(deaths_civilians) as victimes_civiles
from {{ ref('fact_violence_events') }}
where date_start between '2024-01-01' and '2024-12-31'
group by province;

-- C. Période + province (colonne de clustering) : moins de blocs lus encore.
--    Attention : l'estimation (dry run) ne compte pas le gain du clustering ;
--    il se voit seulement après exécution, dans « Octets facturés » des détails du job.
select province, sum(deaths_civilians) as victimes_civiles
from {{ ref('fact_violence_events') }}
where date_start between '2024-01-01' and '2024-12-31'
  and province = 'Ituri'
group by province;
