-- Requêtes pour écrire les constats chiffrés (« insights ») du dashboard et du README.
-- À lancer dans la console BigQuery. Remplacez PROJET par l'ID de votre projet.
-- Chaque requête lit les marts produits par dbt : les chiffres sont donc ceux du dashboard.

-- 1. Victimes civiles par province, toute la période, avec la part de chaque province
select
  province,
  sum(victimes_civiles) as victimes_civiles,
  round(100 * sum(victimes_civiles) / sum(sum(victimes_civiles)) over (), 1) as part_pct
from `PROJET.marts.mart_monthly_province`
group by province
order by victimes_civiles desc
limit 10;

-- 2. Évolution annuelle des victimes civiles en Ituri, Nord-Kivu et Sud-Kivu (depuis 2015)
select
  annee,
  province,
  sum(victimes_civiles) as victimes_civiles
from `PROJET.marts.mart_monthly_province`
where province in ('Ituri', 'Nord-Kivu', 'Sud-Kivu')
  and annee >= 2015
group by annee, province
order by annee, province;

-- 3. Part des violences unilatérales et taux d'incertitude (toute la RDC, toute la période)
select
  round(100 * sum(nb_evenements_unilateraux) / sum(nb_evenements), 1) as part_unilaterale_pct,
  round(100 * sum(nb_evenements_incertains) / sum(nb_evenements), 1) as taux_incertitude_pct,
  sum(nb_evenements) as nb_evenements
from `PROJET.marts.mart_monthly_province`;

-- 4. Les 10 acteurs responsables du plus de victimes civiles (violence unilatérale, type 3)
select
  acteur,
  sum(victimes_civiles) as victimes_civiles,
  sum(nb_evenements) as nb_evenements
from `PROJET.marts.mart_actor_ranking`
where type_of_violence = 3
group by acteur
order by victimes_civiles desc
limit 10;

-- 5. Les territoires à prioriser pour les audiences foraines (récurrence sur 12 mois)
select
  rang_priorite,
  province,
  territoire,
  nb_mois_actifs_12m,
  taux_recurrence_12m_pct,
  victimes_civiles_12m,
  mois_reference
from `PROJET.marts.mart_territory_recurrence`
order by rang_priorite
limit 15;

-- 6. (Bonus BigQuery ML) Prévision des 6 prochains mois par province
select *
from `PROJET.marts.mart_forecast_civilian_deaths`
where type_valeur = 'prévision'
order by province, mois;
