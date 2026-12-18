# Échantillon de test (données FICTIVES)

`ged_events_sample.csv` contient 96 lignes **inventées** (acteurs « Groupe armé fictif A/B/C », lieux « Lieu fictif »),
avec les vrais noms de colonnes du codebook UCDP GED. Elles ne décrivent aucun événement réel.

Elles servent seulement à tester le projet dbt sans BigQuery (cible `local`, DuckDB) :
- 1 doublon d'id (la ligne ingérée en dernier doit être gardée) ;
- 5 événements hors RDC (country_id = 500), qui doivent être filtrés ;
- des événements sans territoire (where_prec = 4).

Les vrais chiffres viennent uniquement de la table `raw.ged_events` dans BigQuery.
