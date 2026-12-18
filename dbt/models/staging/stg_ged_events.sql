{#
  stg_ged_events : une ligne = un événement en RDC, nettoyé et typé.
  C'est le SEUL endroit qui dépend des noms de colonnes de la table brute :
  si le script d'ingestion renomme une colonne, on corrige ici et rien d'autre.
#}

with source as (

    select * from {{ source('ucdp', 'ged_events') }}

),

-- 1. Typage : on force chaque colonne dans le bon type.
--    safe_cast renvoie NULL au lieu de planter si une valeur est illisible.
typed as (

    select
        {{ dbt.safe_cast('id', dbt.type_int()) }}                          as event_id,
        cast(relid as {{ dbt.type_string() }})                              as event_relid,
        {{ dbt.safe_cast('year', dbt.type_int()) }}                        as event_year,
        {{ dbt.safe_cast('type_of_violence', dbt.type_int()) }}            as type_of_violence,
        {{ dbt.safe_cast('conflict_new_id', dbt.type_int()) }}             as conflict_id,
        nullif(trim(cast(conflict_name as {{ dbt.type_string() }})), '')    as conflict_name,
        {{ dbt.safe_cast('dyad_new_id', dbt.type_int()) }}                 as dyad_id,
        nullif(trim(cast(dyad_name as {{ dbt.type_string() }})), '')        as dyad_name,

        -- Acteurs (side_a = auteur dans la violence unilatérale ; side_b = « Civilians »)
        {{ dbt.safe_cast('side_a_new_id', dbt.type_int()) }}               as side_a_id,
        nullif(trim(cast(side_a as {{ dbt.type_string() }})), '')           as side_a,
        nullif(trim(cast(gwnoa as {{ dbt.type_string() }})), '')            as side_a_gwno,
        {{ dbt.safe_cast('side_b_new_id', dbt.type_int()) }}               as side_b_id,
        nullif(trim(cast(side_b as {{ dbt.type_string() }})), '')           as side_b,
        nullif(trim(cast(gwnob as {{ dbt.type_string() }})), '')            as side_b_gwno,

        -- Lieu
        {{ dbt.safe_cast('country_id', dbt.type_int()) }}                  as country_id,
        nullif(trim(cast(country as {{ dbt.type_string() }})), '')          as country,
        {{ clean_admin_name('adm_1') }}                                     as province,
        {{ clean_admin_name('adm_2') }}                                     as territoire,
        nullif(trim(cast(where_coordinates as {{ dbt.type_string() }})), '') as lieu_nom,
        {{ dbt.safe_cast('latitude', dbt.type_float()) }}                  as latitude,
        {{ dbt.safe_cast('longitude', dbt.type_float()) }}                 as longitude,
        {{ dbt.safe_cast('where_prec', dbt.type_int()) }}                  as where_prec,

        -- Dates (acceptées en DATE, TIMESTAMP ou texte AAAA-MM-JJ selon ce que produit l'ingestion)
        {{ dbt.safe_cast(dbt.safe_cast('date_start', dbt.type_timestamp()), 'date') }} as date_start,
        {{ dbt.safe_cast(dbt.safe_cast('date_end', dbt.type_timestamp()), 'date') }}   as date_end,
        {{ dbt.safe_cast('date_prec', dbt.type_int()) }}                   as date_prec,
        {{ dbt.safe_cast('event_clarity', dbt.type_int()) }}               as event_clarity,
        {{ dbt.safe_cast('number_of_sources', dbt.type_int()) }}           as number_of_sources,

        -- Bilans (nombre de morts). On met 0 si vide pour que les sommes restent justes.
        coalesce({{ dbt.safe_cast('deaths_a', dbt.type_int()) }}, 0)         as deaths_a,
        coalesce({{ dbt.safe_cast('deaths_b', dbt.type_int()) }}, 0)         as deaths_b,
        coalesce({{ dbt.safe_cast('deaths_civilians', dbt.type_int()) }}, 0) as deaths_civilians,
        coalesce({{ dbt.safe_cast('deaths_unknown', dbt.type_int()) }}, 0)   as deaths_unknown,
        coalesce({{ dbt.safe_cast('best', dbt.type_int()) }}, 0)             as best,
        coalesce({{ dbt.safe_cast('low', dbt.type_int()) }}, 0)              as low,
        coalesce({{ dbt.safe_cast('high', dbt.type_int()) }}, 0)             as high,

        -- Colonnes techniques ajoutées par le script d'ingestion
        cast(_ged_version as {{ dbt.type_string() }})                       as ged_version,
        {{ dbt.safe_cast('_ingested_at', dbt.type_timestamp()) }}          as ingested_at

    from source

),

-- 2. Filtre RDC + suppression des doublons sur id (méthode « clé + doublons » :
--    on numérote les lignes de chaque id et on ne garde que la première).
deduplicated as (

    select *
    from (
        select
            typed.*,
            row_number() over (
                partition by event_id
                order by {{ var('dedupe_order_by') }}
            ) as row_num
        from typed
        where country_id = {{ var('country_id') }}
          and event_id is not null
    ) as ranked
    where row_num = 1

),

-- 3. Indicateurs de précision et clés de substitution.
--    Les clés sont calculées une seule fois ici : le fait et les dimensions
--    utilisent donc exactement la même formule, et les jointures ne peuvent pas diverger.
final as (

    select
        event_id,
        event_relid,
        event_year,
        type_of_violence,
        conflict_id,
        conflict_name,
        dyad_id,
        dyad_name,
        side_a_id,
        side_a,
        side_a_gwno,
        side_b_id,
        side_b,
        side_b_gwno,
        country_id,
        country,
        province,
        territoire,
        lieu_nom,
        latitude,
        longitude,
        where_prec,
        date_start,
        date_end,
        date_prec,
        event_clarity,
        number_of_sources,
        deaths_a,
        deaths_b,
        deaths_civilians,
        deaths_unknown,
        best,
        low,
        high,

        -- date_prec = 1 : jour exact connu ; where_prec <= 3 : lieu connu au moins au niveau du territoire
        (date_prec = 1)  as date_precise,
        (where_prec <= 3) as lieu_precis,
        -- KPI « taux d'incertitude » : date_prec > 1 ou where_prec >= 4
        (date_prec > 1 or where_prec >= 4) as est_incertain,

        -- Clé de date « intelligente » AAAAMMJJ (ex. 20240315)
        extract(year from date_start) * 10000
            + extract(month from date_start) * 100
            + extract(day from date_start)                                   as date_key,
        {{ dbt_utils.generate_surrogate_key(['province', 'territoire', 'lieu_nom', 'latitude', 'longitude', 'where_prec']) }} as location_key,
        {{ dbt_utils.generate_surrogate_key(['side_a_id']) }}               as actor_a_key,
        {{ dbt_utils.generate_surrogate_key(['side_b_id']) }}               as actor_b_key,
        {{ dbt_utils.generate_surrogate_key(['type_of_violence']) }}        as violence_type_key,

        ged_version,
        ingested_at

    from deduplicated

)

select * from final
