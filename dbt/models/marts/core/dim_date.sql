-- dim_date : une ligne = un jour, de date_spine_start à date_spine_end (calendrier complet,
-- y compris les jours sans événement, pour que les séries temporelles n'aient pas de trous).

with days as (

    {{ dbt_utils.date_spine(
        datepart="day",
        start_date="cast('" ~ var('date_spine_start') ~ "' as date)",
        end_date="cast('" ~ var('date_spine_end') ~ "' as date)"
    ) }}

),

calendar as (

    select cast(date_day as date) as date_jour
    from days

)

select
    extract(year from date_jour) * 10000
        + extract(month from date_jour) * 100
        + extract(day from date_jour)                          as date_key,
    date_jour,
    extract(year from date_jour)                               as annee,
    extract(quarter from date_jour)                            as trimestre,
    extract(month from date_jour)                              as mois_num,
    case extract(month from date_jour)
        when 1 then 'janvier'   when 2 then 'février'  when 3 then 'mars'
        when 4 then 'avril'     when 5 then 'mai'      when 6 then 'juin'
        when 7 then 'juillet'   when 8 then 'août'     when 9 then 'septembre'
        when 10 then 'octobre'  when 11 then 'novembre' when 12 then 'décembre'
    end                                                        as nom_mois,
    -- premier jour du mois : sert d'axe temporel mensuel dans les marts et le dashboard
    cast({{ dbt.date_trunc('month', 'date_jour') }} as date)   as mois
from calendar
