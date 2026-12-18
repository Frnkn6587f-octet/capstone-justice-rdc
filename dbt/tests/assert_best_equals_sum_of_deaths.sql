-- Test de véracité : selon le codebook UCDP, best = deaths_a + deaths_b + deaths_civilians + deaths_unknown.
-- Le test réussit quand cette requête ne renvoie AUCUNE ligne.
select
    event_id,
    best,
    deaths_a + deaths_b + deaths_civilians + deaths_unknown as somme_des_bilans
from {{ ref('fact_violence_events') }}
where best != deaths_a + deaths_b + deaths_civilians + deaths_unknown
