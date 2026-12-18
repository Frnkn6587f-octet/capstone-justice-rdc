-- dim_actor : une ligne = un acteur UCDP (gouvernement, groupe armé ou « civils »).
-- Un acteur peut apparaître comme side_a dans un événement et side_b dans un autre :
-- on empile les deux côtés puis on regroupe par identifiant UCDP.

with sides as (

    select actor_a_key as actor_key, side_a_id as ucdp_actor_id, side_a as nom_acteur, side_a_gwno as gwno
    from {{ ref('stg_ged_events') }}

    union all

    select actor_b_key as actor_key, side_b_id as ucdp_actor_id, side_b as nom_acteur, side_b_gwno as gwno
    from {{ ref('stg_ged_events') }}

)

select
    actor_key,
    ucdp_actor_id,
    max(nom_acteur) as nom_acteur,
    case
        -- UCDP renseigne un code Gleditsch-Ward (gwno) seulement quand l'acteur est un État
        when max(gwno) is not null then 'État'
        when lower(max(nom_acteur)) = 'civilians' then 'Civils'
        else 'Groupe armé non étatique'
    end as type_acteur
from sides
group by actor_key, ucdp_actor_id
