{#
  ml_monthly_civilian_deaths : données d'entraînement du modèle BigQuery ML (bonus).
  Grain = un mois x une province, SANS TROU : un mois sans événement vaut 0 victime.
  (Une série temporelle avec des mois manquants fausserait la prévision.)
  On garde les provinces les plus touchées depuis ml_train_start pour que le modèle
  reste petit et pertinent pour l'Est de la RDC.
#}

with months as (

    {{ dbt_utils.date_spine(
        datepart="month",
        start_date="cast('" ~ var('ml_train_start') ~ "' as date)",
        end_date="cast('" ~ var('date_spine_end') ~ "' as date)"
    ) }}

),

monthly as (

    select
        d.mois,
        f.province,
        sum(f.deaths_civilians) as victimes_civiles
    from {{ ref('fact_violence_events') }} as f
    inner join {{ ref('dim_date') }} as d
        on f.date_key = d.date_key
    where f.province is not null
      and d.date_jour >= cast('{{ var("ml_train_start") }}' as date)
    group by 1, 2

),

top_provinces as (

    select province
    from (
        select
            province,
            row_number() over (order by sum(victimes_civiles) desc, province) as rang
        from monthly
        group by province
    ) as ranked
    where rang <= {{ var('ml_top_provinces') }}

),

last_month as (

    select max(mois) as dernier_mois from monthly

)

select
    cast(m.date_month as date)                 as mois,
    p.province,
    coalesce(x.victimes_civiles, 0)            as victimes_civiles
from months as m
cross join top_provinces as p
cross join last_month as lm
left join monthly as x
    on cast(m.date_month as date) = x.mois
   and p.province = x.province
where cast(m.date_month as date) <= lm.dernier_mois
