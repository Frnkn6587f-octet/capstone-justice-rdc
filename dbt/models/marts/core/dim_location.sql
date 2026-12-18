-- dim_location : une ligne = un lieu géocodé par UCDP
-- (province, territoire, nom du lieu, coordonnées et précision du géocodage).

select
    location_key,
    max(province)   as province,
    max(territoire) as territoire,
    max(lieu_nom)   as lieu_nom,
    max(latitude)   as latitude,
    max(longitude)  as longitude,
    max(where_prec) as where_prec,
    max(case when lieu_precis then 1 else 0 end) = 1 as lieu_precis
from {{ ref('stg_ged_events') }}
group by location_key
