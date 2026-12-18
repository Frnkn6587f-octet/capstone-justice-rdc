# Plan des diapositives (10 diapositives, environ 10 minutes)

Une idée par diapositive, peu de texte, une image ou un chiffre à chaque fois. Le détail est dans le README et la vidéo.

| # | Titre | Contenu | Visuel | Qui parle |
|---|---|---|---|---|
| 1 | Violences contre les civils à l'Est de la RDC : prioriser la justice avec les données | groupe 6, noms, Master Big Data UPC 2026 | une carte de l'Est de la RDC (Ituri, Nord-Kivu, Sud-Kivu) | Benny |
| 2 | Le problème | où et quand frappent les violences contre les civils, quels acteurs ; pour qui : FONAREV, audiences foraines, enquêteurs | trois questions en gros caractères | Benny |
| 3 | Les données | UCDP GED 26.1 : événements mortels géolocalisés de 1989 à 2025, gratuits, citables ; les 5V en une ligne chacune | extrait de 5 lignes du jeu de données | David |
| 4 | L'architecture | 7 couches : Terraform, Kestra, GCS, BigQuery, dbt, Looker Studio, CI | `docs/architecture.png` | Joseph |
| 5 | Infrastructure et reproductibilité | tout est créé par `make infra`, Kestra démarre par `make up`, aucun secret dans Git | capture de « Apply complete! » et de `make help` | Joseph |
| 6 | Ingestion et Data Lake | flow mensuel, retries, contrôles qualité, Parquet par version, relance sans doublon | Gantt Kestra tout vert + dossier GCS | David |
| 7 | Entrepôt et modèle en étoile | 1 fait, 4 dimensions, 3 marts ; partitionnement par mois et clustering | lineage dbt (`docs/lineage.png`) + les deux chiffres d'octets lus | Benny |
| 8 | Le dashboard | KPIs, évolution mensuelle, provinces, acteurs, carte des zones récurrentes | capture du dashboard + lien public | David |
| 9 | Ce que disent les données | 3 constats chiffrés, une recommandation de priorisation ; prévision BigQuery ML en bonus | 3 chiffres en gros | Benny |
| 10 | Limites et suites | UCDP ne compte que les événements mortels ; outil d'aide, pas une preuve judiciaire ; suites : ACLED, données des juridictions | liste courte + « Merci, questions ? » | Joseph |

## Conseils

- Répétez une fois à trois, chronomètre en main : 1 minute par diapositive au plus.
- Gardez le dashboard ouvert dans un onglet : une démonstration en direct de 30 secondes vaut mieux qu'une capture.
- Chacun doit pouvoir répondre sur les couches des autres : voir [COMPRENDRE_ET_DEFENDRE.md](COMPRENDRE_ET_DEFENDRE.md).
- Ajoutez la diapositive « Sources » en annexe si le jury la demande (copie de la section 11 du README).
