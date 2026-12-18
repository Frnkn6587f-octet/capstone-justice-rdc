{#
  mart_monthly_province : grain = un mois x une province x un type de violence.
  Sert la courbe « victimes civiles par mois », les barres par province et les KPI du haut.
  On donne des COMPTES (numérateurs et dénominateurs) et pas des pourcentages :
  le dashboard recalcule les ratios après filtrage (une moyenne de pourcentages serait fausse).
#}

{{ config(
    partition_by=({'field': 'mois', 'data_type': 'date', 'granularity': 'month'} if target.type == 'bigquery' and env_var('DBT_PARTITION', 'true') == 'true' else none),
    cluster_by=(['province', 'type_of_violence'] if target.type == 'bigquery' else none)
) }}

select
    d.mois,
    d.annee,
    coalesce(f.province, 'Province inconnue')                  as province,
    f.type_of_violence,
    v.libelle_court                                            as type_violence,
    count(*)                                                   as nb_evenements,
    sum(case when f.type_of_violence = 3 then 1 else 0 end)    as nb_evenements_unilateraux,
    sum(case when f.est_incertain then 1 else 0 end)           as nb_evenements_incertains,
    sum(f.deaths_civilians)                                    as victimes_civiles,
    sum(f.best)                                                as victimes_total_best,
    sum(f.low)                                                 as victimes_total_low,
    sum(f.high)                                                as victimes_total_high
from {{ ref('fact_violence_events') }} as f
inner join {{ ref('dim_date') }} as d
    on f.date_key = d.date_key
inner join {{ ref('dim_violence_type') }} as v
    on f.violence_type_key = v.violence_type_key
group by 1, 2, 3, 4, 5
