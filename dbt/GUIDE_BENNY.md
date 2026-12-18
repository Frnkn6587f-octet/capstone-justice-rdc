# Guide de Benny : comprendre, lancer et défendre la partie dbt

Ce fichier est pour toi (tu peux le garder hors du dépôt si tu préfères).
Lis-le une fois en entier avant la soutenance : chaque fichier y est expliqué en mots simples.

## 1. Ce qu'il y a dans le dossier dbt/

| Fichier | Rôle en une phrase |
|---|---|
| `dbt_project.yml` | Configuration du projet : où écrire (staging, marts), et les paramètres (`vars`) comme `country_id: 490`. |
| `packages.yml` | Installe `dbt_utils` (clés de substitution, calendrier, tests de plage). |
| `profiles.yml.example` | Comment se connecter à BigQuery, sans aucun secret : tout vient des variables d'environnement. |
| `requirements.txt` | Versions de dbt à installer (dbt Core v1, pas la v2). |
| `macros/generate_schema_name.sql` | Force dbt à écrire dans les datasets `staging` et `marts` créés par Terraform (sinon il écrirait dans `staging_marts`). |
| `macros/clean_admin_name.sql` | Nettoie les noms de province/territoire (retire « province » et « territory »). |
| `macros/train_arima_forecast.sql` | Bonus BigQuery ML : entraîne le modèle et écrit les prévisions. |
| `models/staging/sources.yml` | Déclare la table brute `raw.ged_events`. |
| `models/staging/stg_ged_events.sql` | Nettoyage : types, filtre RDC, doublons, indicateurs de précision, clés. |
| `models/marts/core/*.sql` | Le schéma en étoile : 4 dimensions et la table de faits. |
| `models/marts/reporting/*.sql` | Les 3 tables du dashboard de David. |
| `models/ml/ml_monthly_civilian_deaths.sql` | Données d'entraînement du modèle de prévision. |
| `models/**/_*.yml` | Documentation des colonnes et tests génériques. |
| `seeds/violence_types.csv` | Les 3 types de violence (petit fichier versionné). |
| `tests/*.sql` | Les 2 tests personnalisés de véracité. |
| `analyses/*.sql` | Requêtes pour la preuve d'optimisation et l'évaluation du modèle. |
| `sample_data/` | 96 lignes FICTIVES pour tester sans cloud (DuckDB). |
| `README_modele_de_donnees.md` | Ta section « Modèle de données » à donner à Joseph pour le README. |

## 2. Chaque modèle expliqué

**stg_ged_events (vue).** Une ligne = un événement en RDC. Cinq étapes :
1. *Typage* avec `safe_cast` : si une valeur est illisible, elle devient vide au lieu de faire planter tout le pipeline.
2. *Filtre RDC* `country_id = 490` : 490 est le code Gleditsch-Ward de la RDC. On garde le monde entier dans le Data Lake (Volume) et on filtre ici.
3. *Doublons* : `row_number()` numérote les lignes de chaque `id`, de la plus récemment ingérée à la plus ancienne ; on garde la n° 1. C'est la méthode « clé + doublons » du cours.
4. *Précision* : `date_precise` (jour exact connu), `lieu_precis` (lieu connu au moins au territoire), `est_incertain` (le numérateur du taux d'incertitude).
5. *Clés* : calculées ici une seule fois, pour que le fait et les dimensions ne puissent pas diverger.
C'est le seul fichier qui dépend des noms de colonnes de la table brute. Si David a renommé une colonne, on corrige ici seulement.
C'est une vue (pas de stockage) car elle n'est lue que par dbt pour construire les tables.

**dim_date.** Un jour par ligne, de 1989 à 2027, même les jours sans événement (pour que les courbes n'aient pas de trous).
Clé `date_key` = AAAAMMJJ (ex. 20240315) : c'est la convention habituelle pour une dimension date, lisible et triable.
La colonne `mois` (premier jour du mois) sert d'axe à toutes les courbes mensuelles.

**dim_location.** Un lieu géocodé par ligne : province, territoire, nom du lieu, coordonnées et précision.
La précision fait partie de la clé, car UCDP peut placer deux événements au même point avec une précision différente
(par exemple un village exact, ou le centre de la province quand on ne sait pas mieux).

**dim_actor.** Un acteur par ligne. Un même acteur peut être side_a dans un événement et side_b dans un autre :
on empile les deux côtés (`union all`) puis on regroupe sur l'identifiant UCDP. Type : « État » si UCDP donne un code
Gleditsch-Ward (`gwnoa`/`gwnob`), « Civils » pour la cible des violences unilatérales, sinon « Groupe armé non étatique ».

**dim_violence_type.** Trois lignes, venues d'un seed : 1 étatique, 2 non étatique, 3 unilatérale contre les civils.
Un seed, car c'est une liste fixe tirée du codebook : elle vit dans Git, pas dans une table brute.

**fact_violence_events.** Le fait : un événement par ligne (c'est le grain). Il contient les 5 clés vers les dimensions,
les mesures (bilans) et quelques colonnes recopiées pour le partitionnement et le clustering.
`conflict_name` et `dyad_name` restent dans le fait sans table à part (« dimensions dégénérées »).

**mart_monthly_province.** Mois × province × type. Pour la courbe des victimes civiles, les barres par province et les KPI du haut.

**mart_actor_ranking.** Mois × province × acteur × type. Pour le top 10 des acteurs. Le grain fin permet de garder les filtres du dashboard.

**mart_territory_recurrence.** Un territoire par ligne, avec le nombre de mois actifs sur les 12 derniers mois et un rang de priorité.
« 12 derniers mois » = jusqu'au dernier mois présent dans les données, car une version GED s'arrête fin décembre de l'année précédente.

**ml_monthly_civilian_deaths + train_arima_forecast (bonus).** Série mensuelle sans trou (un mois sans événement = 0)
pour les 6 provinces les plus touchées depuis 2010, puis un modèle `ARIMA_PLUS` qui prévoit 6 mois avec un intervalle à 90 %.

## 3. Les questions probables du jury

**Fait ou dimension ?** Le fait contient ce qu'on mesure (les morts) au grain choisi ; les dimensions décrivent le contexte (quand, où, qui, quel type). On filtre et on groupe par les dimensions, on additionne les mesures du fait.

**Pourquoi ce grain (un événement) ?** C'est le niveau le plus fin que fournit UCDP. On peut toujours agréger un événement en mois ou en province, jamais l'inverse.

**Pourquoi partitionner par mois et pas par jour ?** ~450 mois depuis 1989. Par jour, ce serait plus de 13 000 partitions, au-delà de la limite de 10 000 de BigQuery, et chaque partition serait minuscule. Le dashboard filtre par période, donc BigQuery ne lit que les mois demandés.

**Pourquoi ce clustering ?** Province, type de violence et acteur sont les filtres du dashboard. Dans chaque partition, BigQuery range les lignes par ces colonnes ; un filtre sur une province saute les blocs des autres.

**Quel est le gain réel ?** Montre la capture des octets traités : la requête de 2024 lit beaucoup moins que la requête sans filtre. Sois honnête : pour la RDC seule, la table est petite (quelques Mo), donc l'économie en argent est faible aujourd'hui ; le principe compte quand on passe au fichier mondial ou aux mises à jour mensuelles. BigQuery facture aussi un minimum de 10 Mo par table lue en tarif à la demande.

**À quoi servent les tests ?** Ils vérifient la qualité à chaque exécution : clés uniques et non vides, chaque événement relié à une dimension existante, valeurs autorisées, et deux règles du codebook (bas ≤ meilleur ≤ haut, meilleur = somme des quatre bilans). Si un test échoue, `dbt build` s'arrête avant d'alimenter le dashboard.

**Pourquoi des comptes et pas des pourcentages dans les marts ?** Une moyenne de pourcentages est fausse dès qu'on filtre. Le dashboard additionne les numérateurs et les dénominateurs, puis divise.

**Limite à dire.** UCDP ne compte que les événements mortels de violence organisée. Les violences sexuelles non mortelles et les dossiers judiciaires n'y sont pas. C'est un outil de priorisation, pas une preuve.

## 4. Commandes à lancer sur ton Mac (avec ton accès GCP)

```bash
cd dbt
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# 1. Se connecter avec ton compte Google (celui auquel Joseph a donné l'accès IAM)
gcloud auth application-default login

# 2. Variables : mêmes valeurs que dans le .env de Joseph
export GCP_PROJECT_ID=justice-rdc-xxxx      # l'ID exact du projet
export GCP_LOCATION=EU                      # la région des datasets (EU, US ou ex. europe-west1)
cp profiles.yml.example profiles.yml
export DBT_PROFILES_DIR=.

# 3. Vérifier la connexion, installer dbt_utils, tout construire et tester
dbt debug
dbt deps
dbt build

# 4. Bonus BigQuery ML
dbt run-operation train_arima_forecast

# 5. Documentation et lineage (s'ouvre sur http://localhost:8080)
dbt docs generate
dbt docs serve
```

Dans la page qui s'ouvre, clique sur l'icône du graphe en bas à droite, puis fais une capture : `docs/lineage.png`.

**Preuve d'optimisation** (remplace PROJET par ton ID) :
```bash
bq query --use_legacy_sql=false --dry_run 'select province, sum(deaths_civilians) from `PROJET.marts.fact_violence_events` group by province'
bq query --use_legacy_sql=false --dry_run 'select province, sum(deaths_civilians) from `PROJET.marts.fact_violence_events` where date_start between "2024-01-01" and "2024-12-31" group by province'
```
Ou colle ces requêtes dans la console BigQuery : le nombre d'octets s'affiche en haut à droite avant l'exécution. Fais une capture de chacune.

**Sans cloud** (pour vérifier que tout marche) : `DBT_TARGET=local dbt build` construit les 11 objets (seed, vue et tables) et lance les 56 tests sur l'échantillon fictif.

## 5. À vérifier avec David et Joseph

- **David** : la table `raw.ged_events` doit garder les noms de colonnes du CSV UCDP en minuscules (`id`, `date_start`, `adm_1`, `side_a_new_id`, `gwnoa`…) et ajouter `_ingested_at` et `_ged_version`. Si un nom diffère, corrige uniquement `stg_ged_events.sql`.
- **David** : la version GED. Votre fiche parle de la 25.1 (1989-2024) ; UCDP a publié la 26.1, qui couvre 1989-2025. Les deux marchent avec ce code.
- **Joseph** : les noms de variables (`GCP_PROJECT_ID`, `GCP_LOCATION`, `GOOGLE_APPLICATION_CREDENTIALS`) doivent être les mêmes que dans `.env.example`. Dans Kestra : `DBT_TARGET=prod`, puis `dbt deps`, `dbt build` et, si vous voulez le bonus automatique, `dbt run-operation train_arima_forecast`.
- **Joseph** : `GCP_LOCATION` doit être la région où Terraform a créé les datasets, sinon BigQuery refuse les requêtes.

## 6. Ce que je n'ai pas pu tester

- Je n'ai pas pu télécharger le vrai fichier GED (le site UCDP n'était pas joignable depuis mon environnement). J'ai vérifié les noms de colonnes dans le codebook officiel 26.1 et testé la logique sur 96 lignes fictives.
- Je n'ai pas accès à votre BigQuery : `dbt build` complet, partitionnement réel, BigQuery ML et octets traités sont à lancer chez toi. Le SQL BigQuery a été généré et relu, et `dbt parse` passe sans avertissement.
- Les noms de province viennent de mon souvenir du format UCDP (« Nord-Kivu province ») : regarde 5 lignes de `stg_ged_events` après le premier `dbt build` pour confirmer.

## 7. Intégrité académique

Le guide applique une tolérance zéro : tout code non attribué est sanctionné. Votre règle de groupe dit de citer toute source dans le README.
La section « Sources et outils » de `README_modele_de_donnees.md` cite UCDP, dbt, dbt_utils, BigQuery et l'aide de l'IA ; adapte-la à ce que ton groupe a décidé.
Surtout, relis chaque fichier : le jury te demandera d'expliquer n'importe quelle ligne.
