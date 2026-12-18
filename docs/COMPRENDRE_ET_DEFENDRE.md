# Comprendre et défendre le projet

Pour chaque couche : ce qu'elle fait en mots simples, pourquoi ce choix, et les questions probables du jury avec une
réponse courte. Chaque membre doit pouvoir répondre sur **toutes** les couches, pas seulement la sienne.

---

## Le projet en 30 secondes

On récupère chaque mois les événements violents géolocalisés de l'UCDP, on les contrôle et on les range dans un Data Lake,
on les charge dans BigQuery, dbt les transforme en un modèle en étoile et en tables prêtes pour le dashboard, et Looker
Studio montre où et quand les civils sont touchés et par quels acteurs. Le but : aider à choisir où envoyer les enquêtes,
les audiences foraines et les réparations du FONAREV. Tout se recrée avec quelques commandes `make`.

---

## 1. Les données (UCDP GED)

**En mots simples.** L'UCDP (université d'Uppsala) recense chaque événement de violence organisée qui a fait au moins un mort,
avec la date, le lieu (coordonnées GPS), les acteurs et le nombre de morts (estimation basse, meilleure, haute).
La version 26.1 couvre 1989 à 2025, le monde entier. On filtre la RDC dans dbt.

**Les trois types de violence.** 1 = conflit entre un État et un groupe armé ; 2 = entre groupes armés ;
3 = violence unilatérale, c'est-à-dire un acteur armé qui tue des civils. Le type 3 est le cœur de notre sujet.

| Question du jury | Réponse |
|---|---|
| Pourquoi UCDP et pas ACLED ? | UCDP est gratuit sans compte, citable (article scientifique), stable et versionné. ACLED est plus détaillé mais demande un compte et a des conditions d'usage plus strictes. C'est une suite possible. |
| Vos 5V ? | Volume : des centaines de milliers d'événements dans le monde (on donnera le chiffre exact après le premier chargement). Vélocité : une version annuelle, plus des versions mensuelles « Candidate ». Variété : chiffres, dates, coordonnées, textes. Véracité : chaque événement a une précision de date et de lieu, et trois estimations du bilan. Valeur : prioriser la justice. |
| Quelle limite principale ? | UCDP ne compte que les événements **mortels**. Les violences sexuelles, les pillages et les déplacements sans mort n'y sont pas. L'outil aide à prioriser, ce n'est pas une preuve judiciaire. |
| Que veut dire `best`, `low`, `high` ? | Trois estimations du nombre de morts. `best` est la plus probable, et doit être égale à la somme des morts par camp ; on le teste. |

---

## 2. Infrastructure as Code (Terraform) · Joseph

**En mots simples.** Au lieu de cliquer dans la console Google, on décrit dans des fichiers ce qu'on veut : un bucket,
trois datasets BigQuery (`raw`, `staging`, `marts`), un compte de service et ses droits. `terraform apply` crée tout,
`terraform destroy` supprime tout. Résultat : n'importe qui recrée la même infrastructure.

| Question | Réponse |
|---|---|
| Pourquoi un compte de service ? | Kestra et dbt ont besoin d'un accès au cloud sans utiliser le compte personnel d'un membre. Il n'a que trois rôles : écrire dans le bucket, écrire dans BigQuery, lancer des requêtes. C'est le principe du moindre privilège. |
| Où est la clé ? | Créée par `make key` dans `secrets/`, montée en lecture seule dans Kestra, jamais dans Git (`.gitignore`). On l'a vérifié avec `git log -p | grep -i private_key`. |
| Pourquoi la clé n'est-elle pas créée par Terraform ? | La clé se retrouverait en clair dans le fichier d'état Terraform. |
| Le bucket est-il public ? | Non : accès uniforme et « public access prevention » forcé. |
| Pourquoi trois datasets ? | Une couche par niveau de traitement : brut, nettoyé, prêt pour l'analyse. On sait toujours d'où vient une donnée. |

---

## 3. Conteneurs (Docker Compose) · Joseph

**En mots simples.** `docker compose up` démarre deux programmes isolés : Postgres (la mémoire de Kestra) et Kestra.
Notre image Kestra ajoute Python, pandas et dbt, pour que le pipeline tourne pareil sur tous les ordinateurs.

| Question | Réponse |
|---|---|
| Pourquoi Postgres ? | Kestra y garde l'historique des exécutions et la file d'attente. Ses données survivent à un redémarrage grâce aux volumes Docker. |
| Où sont les mots de passe ? | Dans `.env`, jamais commité. `docker-compose.yml` ne contient que des noms de variables. |

---

## 4. Ingestion et orchestration (Kestra + script Python) · David et Joseph

**En mots simples.** Le flow `ingest_ucdp_ged` tourne le 1er de chaque mois à 6 h (heure de Kinshasa) :

1. le script télécharge le zip UCDP, vérifie que les colonnes attendues sont là, contrôle chaque ligne et écrit un Parquet ;
2. le Parquet va dans le bucket, dans un dossier par version (`version=26.1/`) ;
3. BigQuery charge ce Parquet dans `raw.ged_events` en **remplaçant** la table ;
4. une requête vérifie qu'il n'y a aucun doublon d'identifiant, sinon le flow s'arrête en erreur ;
5. le sous-flow `transform_dbt` lance dbt, BigQuery ML et la documentation.

**Contrôles qualité du script** (une ligne fautive est mise de côté dans `rejected_rows.csv` avec son motif,
le reste continue) : identifiant manquant ou en double, bilan négatif, `low > best` ou `best > high`,
somme des morts différente de `best`, coordonnées impossibles, type de violence inconnu, date de fin avant le début.
Si plus de 5 % des lignes sont rejetées, le flow s'arrête : c'est le signe que le format a changé.

| Question | Réponse |
|---|---|
| C'est quoi l'idempotence ? | Relancer le flow donne exactement le même résultat, sans doublon : même chemin dans le bucket, table remplacée (`WRITE_TRUNCATE`), une seule exécution à la fois. On le montre dans la vidéo. |
| Que se passe-t-il si UCDP ne répond pas ? | Trois nouvelles tentatives, avec une attente qui grandit (1 min, puis plus). Ensuite le flow est en erreur et visible dans Kestra. |
| Pourquoi Parquet et pas CSV ? | Format en colonnes, compressé (246 Mo de CSV donnent environ 3 Mo en test) et typé : une date reste une date. BigQuery ne lit que les colonnes utiles. |
| Pourquoi garder le monde entier dans le lac ? | Le lac garde la donnée brute telle quelle. Filtrer la RDC est une règle métier, donc dans dbt, où elle est documentée et testée. |
| Comment ajouter les données de 2026 ? | Lancer le flow avec une version mensuelle « Candidate » (`ged_version = 26.0.10` par exemple). |

---

## 5. Data Warehouse et transformations (BigQuery + dbt) · Benny

**En mots simples.** dbt est un outil qui transforme les tables avec du SQL versionné, testé et documenté.
On passe de `raw.ged_events` (le monde, brut) à `staging.stg_ged_events` (la RDC, nettoyée), puis à un **schéma en étoile** :
une table de faits (un événement par ligne, avec les nombres de morts) entourée de dimensions (date, lieu, acteur, type
de violence). Ensuite trois tables « marts » préparent exactement ce dont le dashboard a besoin.

**Les trois marts et les KPIs**
- `mart_monthly_province` : victimes par province et par mois, et la part des violences contre les civils.
- `mart_actor_ranking` : les acteurs responsables, classés par victimes civiles.
- `mart_territory_recurrence` : pour chaque territoire, sur combien des 12 derniers mois il y a eu au moins un événement.
  Un territoire est « récurrent » s'il est touché au moins 6 mois sur 12.

| Question | Réponse |
|---|---|
| Pourquoi un schéma en étoile ? | Les questions du dashboard sont toujours « combien, par date, par lieu, par acteur ». Le fait porte les nombres, les dimensions portent les descriptions, et chaque filtre est une simple jointure. |
| Pourquoi partitionner par mois ? | Le dashboard filtre par période : BigQuery ne lit que les mois demandés. Par jour, on aurait plus de 13 000 petites partitions, au-delà de la limite de 10 000. On l'a prouvé avec les octets lus avec et sans filtre. |
| Pourquoi ce clustering ? | `province`, `type_of_violence`, `side_a` sont les trois filtres du dashboard. Dans chaque partition, les lignes sont triées sur ces colonnes, donc un filtre lit moins de blocs. |
| Comment testez-vous la qualité ? | `dbt build` lance des tests : clés uniques et non vides, liens entre le fait et chaque dimension, valeurs acceptées, et deux tests à nous (`low <= best <= high`, et `best` égal à la somme des morts). Un test en échec bloque la suite. |
| Pourquoi la part des violences contre les civils est-elle calculée dans le dashboard ? | Les marts donnent des comptes. Un pourcentage pré-calculé deviendrait faux dès qu'on filtre plusieurs provinces ; une somme divisée par une somme reste juste. |
| Et les acteurs ? | On attribue les morts civils à `side_a` (l'auteur) seulement pour le type 3. Pour les types 1 et 2, les civils sont pris entre deux camps et l'auteur n'est pas connu. |
| Le lineage, c'est quoi ? | Le graphe que dbt dessine tout seul : quelle table est construite à partir de quelle autre. Il prouve qu'on sait d'où vient chaque chiffre. |
| Le bonus BigQuery ML ? | Un modèle `ARIMA_PLUS` par province apprend la série mensuelle des victimes civiles et prévoit 6 mois, avec une fourchette à 90 %. C'est une tendance indicative, pas une prédiction d'attaque. |

---

## 6. Dashboard (Looker Studio) · David

**En mots simples.** Une page publique, branchée sur les marts : chiffres clés en haut, courbe mensuelle, victimes par
province, top des acteurs, carte des territoires récurrents, tableau des priorités, et des filtres.

| Question | Réponse |
|---|---|
| Où sont vos tuiles temporelle et catégorielle ? | La courbe des victimes civiles par mois (temporelle) ; les barres par province et par acteur (catégorielles). |
| Comment un juge ou le FONAREV s'en servirait ? | Choisir une province et une période, regarder les territoires en tête du tableau des priorités et les acteurs principaux : ce sont les candidats pour une audience foraine ou une mission d'enquête. |
| Les chiffres sont-ils à jour ? | Ils suivent la dernière version UCDP chargée ; le flow mensuel les rafraîchit. |

---

## 7. Qualité, CI et reproductibilité · tout le groupe

- `make test` : 31 tests pytest sur le script et les flows, sans cloud.
- `make test-dbt` : tout le projet dbt sur un petit échantillon fictif, avec DuckDB, sans cloud.
- GitHub Actions refait ces vérifications à chaque push, plus `terraform validate` et `docker compose config`.
- Le test du clone à partir de zéro montre que le README suffit pour tout relancer.

| Question | Réponse |
|---|---|
| Que vérifie la CI sans accès au cloud ? | Le code Python, la syntaxe Terraform, la structure dbt (et son exécution sur l'échantillon), la configuration Docker. Le vrai pipeline cloud se vérifie avec `make ingest`. |
| Avez-vous utilisé une IA ? | Dire la vérité, comme dans la section « Sources et outils » du README : ce qui a été aidé, et ce que vous avez relu, testé et compris vous-mêmes. |

---

## Si une démonstration plante pendant la soutenance

Restez calme et montrez la capture correspondante (Gantt Kestra, lineage, octets lus, dashboard). Expliquez ce que la
commande aurait fait. Le jury note la compréhension autant que la démonstration.
