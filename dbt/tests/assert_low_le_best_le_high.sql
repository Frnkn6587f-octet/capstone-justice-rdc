-- Test de véracité : l'estimation basse ne dépasse jamais la meilleure, qui ne dépasse jamais la haute.
-- Le test réussit quand cette requête ne renvoie AUCUNE ligne.
select
    event_id,
    low,
    best,
    high
from {{ ref('fact_violence_events') }}
where not (low <= best and best <= high)
