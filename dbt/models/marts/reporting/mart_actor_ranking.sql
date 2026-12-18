{#
  mart_actor_ranking : grain = un mois x une province x un acteur (side_a) x un type de violence.
  Le grain fin permet au dashboard de garder les filtres période / province / type,
  puis d'afficher les 10 acteurs avec la plus grande somme de victimes civiles.
  Attention : attribuer les morts civils à side_a n'a de sens que pour le type 3
  (violence unilatérale), où side_a est l'auteur. Pour le KPI, filtrer type_of_violence = 3.
#}

{{ config(
    partition_by=({'field': 'mois', 'data_type': 'date', 'granularity': 'month'} if target.type == 'bigquery' and env_var('DBT_PARTITION', 'true') == 'true' else none),
    cluster_by=(['province', 'type_of_violence', 'acteur'] if target.type == 'bigquery' else none)
) }}

with by_actor as (

    select
        d.mois,
        d.annee,
        coalesce(f.province, 'Province inconnue') as province,
        f.type_of_violence,
        a.actor_key,
        a.nom_acteur                               as acteur,
        a.type_acteur,
        count(*)                                   as nb_evenements,
        sum(f.deaths_civilians)                    as victimes_civiles,
        sum(f.best)                                as victimes_total_best
    from {{ ref('fact_violence_events') }} as f
    inner join {{ ref('dim_date') }} as d
        on f.date_key = d.date_key
    inner join {{ ref('dim_actor') }} as a
        on f.actor_a_key = a.actor_key
    group by 1, 2, 3, 4, 5, 6, 7

),

-- rang de chaque acteur sur toute la période, selon les victimes civiles de la violence unilatérale
overall_rank as (

    select
        actor_key,
        dense_rank() over (order by sum(victimes_civiles) desc) as rang_global_unilateral
    from by_actor
    where type_of_violence = 3
    group by actor_key

)

select
    b.mois,
    b.annee,
    b.province,
    b.type_of_violence,
    b.actor_key,
    b.acteur,
    b.type_acteur,
    b.nb_evenements,
    b.victimes_civiles,
    b.victimes_total_best,
    r.rang_global_unilateral
from by_actor as b
left join overall_rank as r
    on b.actor_key = r.actor_key
