{#
  mart_territory_recurrence : grain = un territoire (adm_2) d'une province.
  KPI de récurrence = nombre de mois avec au moins 1 événement sur les 12 derniers mois / 12.
  Les « 12 derniers mois » finissent au dernier mois présent dans les données
  (et non à la date du jour : une version GED s'arrête à la fin de l'année précédente).
  Les événements sans territoire connu (where_prec >= 4) sont exclus ici,
  car on ne peut pas les rattacher à un territoire ; ils restent dans mart_monthly_province.
#}

with monthly as (

    select
        f.province,
        l.territoire,
        d.mois,
        count(*)                as nb_evenements,
        sum(f.deaths_civilians) as victimes_civiles,
        avg(l.latitude)         as latitude,
        avg(l.longitude)        as longitude
    from {{ ref('fact_violence_events') }} as f
    inner join {{ ref('dim_date') }} as d
        on f.date_key = d.date_key
    inner join {{ ref('dim_location') }} as l
        on f.location_key = l.location_key
    where l.territoire is not null
    group by 1, 2, 3

),

reference_month as (

    select max(mois) as mois_reference from monthly

),

flagged as (

    select
        m.*,
        r.mois_reference,
        -- vrai si le mois fait partie de la fenêtre des 12 derniers mois
        (m.mois > cast({{ dbt.dateadd('month', -1 * var('recurrence_window_months'), 'r.mois_reference') }} as date)
         and m.mois <= r.mois_reference) as dans_fenetre
    from monthly as m
    cross join reference_month as r

),

per_territory as (

    select
        coalesce(province, 'Province inconnue')                         as province,
        territoire,
        max(mois_reference)                                              as mois_reference,
        sum(case when dans_fenetre then 1 else 0 end)                    as nb_mois_actifs_12m,
        sum(case when dans_fenetre then nb_evenements else 0 end)        as nb_evenements_12m,
        sum(case when dans_fenetre then victimes_civiles else 0 end)     as victimes_civiles_12m,
        count(*)                                                         as nb_mois_actifs_total,
        sum(nb_evenements)                                               as nb_evenements_total,
        sum(victimes_civiles)                                            as victimes_civiles_total,
        min(mois)                                                        as premier_mois_actif,
        max(mois)                                                        as dernier_mois_actif,
        avg(latitude)                                                    as latitude,
        avg(longitude)                                                   as longitude
    from flagged
    group by 1, 2

)

select
    province,
    territoire,
    mois_reference,
    nb_mois_actifs_12m,
    round(100.0 * nb_mois_actifs_12m / {{ var('recurrence_window_months') }}, 1) as taux_recurrence_12m_pct,
    (nb_mois_actifs_12m >= {{ var('recurrence_threshold_months') }})              as est_zone_recurrente,
    nb_evenements_12m,
    victimes_civiles_12m,
    nb_mois_actifs_total,
    nb_evenements_total,
    victimes_civiles_total,
    premier_mois_actif,
    dernier_mois_actif,
    latitude,
    longitude,
    -- ordre de priorité pour les audiences foraines : d'abord la récurrence, puis les victimes récentes
    row_number() over (
        order by nb_mois_actifs_12m desc, victimes_civiles_12m desc, victimes_civiles_total desc, province, territoire
    ) as rang_priorite
from per_territory
