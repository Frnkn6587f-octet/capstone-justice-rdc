# Guide de lancement : de zéro sur un Mac jusqu'à la soumission

Ce guide suit l'ordre réel du travail. Chaque étape dit **qui** la fait et **combien de temps** elle prend environ.

- **[À la main]** : une action dans un navigateur ou une application (compte, clic, capture d'écran). Personne ne peut la faire à votre place.
- **[Terminal]** : des commandes à copier dans le Terminal du Mac, depuis le dossier du dépôt sauf indication contraire.

Remise : **vendredi 18 décembre 2026 à 20 h** (limite absolue 23 h 59). Soutenance le samedi 19.

### Planning conseillé

| Quand | Quoi | Étapes |
|---|---|---|
| Jeudi soir | outils, projet Google Cloud, image Docker (longue à télécharger) | 1 à 6 |
| Vendredi matin | infrastructure, pipeline, dbt, preuves | 7 à 12 |
| Vendredi début d'après-midi | dashboard public et constats | 13 à 14 |
| Vendredi fin d'après-midi | test du clone, vidéo, envoi | 15 à 18 |

---

## Partie A. Préparer le Mac

### 1. Installer les outils **[Terminal]** (30 à 45 min)

```bash
xcode-select --install                     # fournit git et make (fenêtre à valider)
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"   # Homebrew, si absent
brew install python@3.12
brew install --cask gcloud-cli             # Google Cloud CLI : gcloud, bq, gsutil
brew tap hashicorp/tap && brew install hashicorp/tap/terraform
```

**[À la main]** Installez **Docker Desktop** depuis https://www.docker.com/products/docker-desktop/ (choisir « Apple Silicon »
ou « Intel » selon votre Mac, menu Pomme > À propos de ce Mac). Ouvrez-le une fois, puis dans
*Settings > Resources* mettez au moins **4 Go de mémoire**.

Vérification :

```bash
python3.12 --version && gcloud --version && terraform -version && docker --version && make --version
```

### 2. Récupérer le dépôt **[Terminal]** (5 min)

Décompressez `capstone-justice_repo.zip` dans votre dossier de travail, puis :

```bash
cd ~/Documents/capstone-justice            # adaptez le chemin
cp .env.example .env
```

### 3. Lancer tout de suite la construction de l'image Kestra **[Terminal]** (20 à 60 min selon la connexion)

L'image Kestra pèse environ **5 Go**. Lancez-la maintenant, elle se télécharge pendant que vous faites les étapes 4 à 6 :

```bash
docker compose build
```

Si Docker affiche `toomanyrequests` (limite de téléchargement de Docker Hub), créez un compte gratuit sur
https://hub.docker.com, faites `docker login`, puis relancez la commande.

---

## Partie B. Google Cloud

### 4. Décider qui porte le projet Google Cloud **[À la main]** (5 min)

D'après le partage des tâches, **Joseph** (plateforme) crée normalement le projet. Demandez-lui avant toute chose :

- s'il a déjà créé le projet (et son **ID**, par exemple `justice-rdc-4821`) ;
- s'il veut vous ajouter comme membre (il met votre adresse dans `terraform/terraform.tfvars`, voir étape 7).

Si personne ne l'a fait, faites l'étape 5 vous-même et donnez ensuite l'ID aux deux autres.

### 5. Créer le projet et la facturation **[À la main]** (15 min)

1. Allez sur https://console.cloud.google.com et activez l'**essai gratuit** (300 $ de crédit pendant 90 jours ;
   une carte est demandée pour vérifier l'identité, rien n'est prélevé sans passage manuel à un compte payant).
2. En haut, *Sélecteur de projet > Nouveau projet*. Nom : `justice-rdc`. Notez l'**ID** affiché (il est unique, avec des chiffres).
3. *Facturation > Budgets et alertes > Créer un budget* : 10 $, alertes à 50 %, 90 % et 100 %. Le projet coûte quelques centimes,
   mais l'alerte vous protège d'une erreur.

Puis **[Terminal]** :

```bash
gcloud auth login                                   # ouvre le navigateur
gcloud config set project <ID_DU_PROJET>
gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com
gcloud auth application-default login               # identifiants utilisés par Terraform et dbt (cible dev)
gcloud auth application-default set-quota-project <ID_DU_PROJET>
```

#### Plan B : BigQuery Sandbox, sans carte bancaire

Si l'essai gratuit est refusé (carte non acceptée par exemple), BigQuery Sandbox fonctionne sans facturation.
Ce qu'on perd :

| Fonction | Avec facturation | Sandbox |
|---|---|---|
| Cloud Storage (Data Lake) | oui | **non** : le Parquet reste sur le Mac |
| Kestra charge GCS puis BigQuery | oui | **non** : on lance `make ingest-sandbox` à la main |
| Tables BigQuery | permanentes | **expirent après 60 jours** (suffisant pour l'examen) |
| dbt, BigQuery ML, Looker Studio | oui | oui |

Commandes du plan B : `make infra-sandbox`, `make key`, `make ingest-sandbox`, puis `make dbt` et `make ml`.
Dites-le dans le README (section Limites) : le jury verra que la couche Data Lake a été simplifiée, c'est moins de points
mais un projet qui tourne. Préférez le plan A si possible.

### 6. Remplir le fichier `.env` **[À la main, dans un éditeur]** (5 min)

```bash
open -e .env
```

| Variable | Exemple | Remarque |
|---|---|---|
| `GCP_PROJECT_ID` | `justice-rdc-4821` | l'ID de l'étape 5 |
| `GCP_LOCATION` | `EU` | gardez la même valeur pour toute l'équipe |
| `GCS_BUCKET` | `justice-rdc-lake-4821` | unique au monde : ajoutez les chiffres de l'ID |
| `KESTRA_USER` | `admin@justice-rdc.local` | doit ressembler à une adresse e-mail |
| `KESTRA_PASSWORD` | 8 caractères au moins, une majuscule et un chiffre | inventé par vous |
| `POSTGRES_PASSWORD` | un autre mot de passe inventé | |

Ce fichier ne part jamais sur GitHub (il est dans `.gitignore`).

---

## Partie C. Faire tourner le pipeline

### 7. Créer l'infrastructure avec Terraform **[Terminal]** (5 min)

Facultatif : pour donner l'accès aux deux autres membres, copiez `terraform/terraform.tfvars.example` en
`terraform/terraform.tfvars` et mettez leurs adresses Google (`"user:prenom.nom@gmail.com"`).

```bash
make setup      # environnement Python local (.venv), une seule fois
make test       # 31 tests, sans cloud : doit afficher « passed »
make infra      # Terraform affiche le plan (16 ressources), tapez « yes »
```

**[À la main]** Capture d'écran de la fin de `make infra` (« Apply complete! ») et de la console BigQuery qui montre
les datasets `raw`, `staging` et `marts`. Elles servent pour la vidéo et les diapositives.

### 8. Créer la clé du compte de service, sans la mettre dans Git **[Terminal]** (1 min)

```bash
make key
git status --ignored | grep secrets        # la clé doit apparaître comme ignorée
```

La clé est écrite dans `secrets/gcp-sa-key.json`. Ne l'envoyez à personne par message : chaque membre crée la sienne
avec `make key` sur sa machine.

### 9. Démarrer Kestra **[Terminal]** (2 à 5 min si l'image est déjà construite)

```bash
make up
```

**[À la main]** Ouvrez http://localhost:8080, connectez-vous avec `KESTRA_USER` et `KESTRA_PASSWORD`.
Dans *Flows*, le namespace `justice.rdc` contient `ingest_ucdp_ged` et `transform_dbt`.

### 10. Lancer le flow **[Terminal ou À la main]** (5 à 15 min)

```bash
make ingest
```

ou, dans l'interface : `ingest_ucdp_ged` > *Execute* > laisser `ged_version = 26.1` > *Execute*.

Ce qui se passe : téléchargement du zip UCDP, contrôles qualité, Parquet dans `gs://<bucket>/bronze/ucdp_ged/version=26.1/`,
chargement de `raw.ged_events`, vérification des doublons, puis le sous-flow `transform_dbt` (dbt build, BigQuery ML, docs).

**[À la main]** Captures pour la vidéo : la vue *Gantt* de l'exécution (toutes les tâches en vert), l'onglet *Logs*
de `ingest_to_lake` (lignes lues, gardées, rejetées), l'onglet *Outputs* (`quality_report.json`), et le dossier
dans Cloud Storage.

**Idempotence** : relancez une seconde fois. Le log de `log_summary` doit donner exactement le même nombre de lignes :
même chemin GCS, table remplacée (`WRITE_TRUNCATE`), pas de doublon. C'est un point à montrer au jury.

Si une tâche échoue : cliquez dessus, onglet *Logs*, et envoyez-moi le message.

### 11. Documentation dbt et lineage **[Terminal puis À la main]** (5 min)

```bash
make dbt-docs        # ouvre http://localhost:8081
```

**[À la main]** Dans la page, cliquez sur l'icône bleue en bas à droite (*View Lineage Graph*). Faites une capture,
enregistrez-la sous `docs/lineage.png`. Arrêtez ensuite avec `Ctrl+C`.

### 12. Preuve de l'optimisation **[Terminal puis À la main]** (10 min)

```bash
make proof
```

La commande affiche les octets lus par la même requête **sans** et **avec** filtre sur 2024. Pour les captures :
**[À la main]** collez les deux requêtes de `dbt/analyses/preuve_optimisation.sql` dans l'éditeur BigQuery
(remplacez le nom du projet) ; en haut à droite, BigQuery indique « Cette requête traitera X Mo ». Enregistrez
`docs/bytes_sans_filtre.png` et `docs/bytes_avec_filtre.png`, puis reportez les deux chiffres dans le tableau
« Preuve » du README (section 5.4).

---

## Partie D. Dashboard et constats

### 13. Construire le dashboard Looker Studio **[À la main]** (1 h 30)

Suivez [dashboard/README.md](../dashboard/README.md), étapes A à K : connexion aux tables `marts`, les 4 indicateurs,
la courbe mensuelle, les barres par province, le top acteurs, la carte, le tableau des territoires, les filtres.

Pour le rendre public : *Partager > Gérer l'accès > Toute personne disposant du lien sur Internet > Lecteur*.
Gardez les **identifiants du propriétaire** sur chaque source de données (sinon le visiteur voit une erreur).
Vérifiez dans une **fenêtre de navigation privée** que le lien s'ouvre sans connexion.

Collez le lien dans le tableau en haut du README. Exportez une capture de la page en `docs/dashboard.png`.

### 14. Écrire les constats **[Terminal puis À la main]** (30 min)

Lancez les requêtes de `dashboard/insights_queries.sql` dans BigQuery (remplacez `PROJET`), puis écrivez 3 constats
chiffrés dans la section 5.6 du README. Un bon constat dit ce qu'on voit, avec un chiffre, et ce que ça change pour
la priorisation (par exemple : quelle province et quel territoire pour une audience foraine).
Complétez aussi la taille du fichier et le nombre de lignes dans `docs/dictionnaire_donnees.md`.

---

## Partie E. GitHub, test final et remise

### 15. Publier sur GitHub **[À la main puis Terminal]** (15 min)

**[À la main]** Sur https://github.com/new, créez un dépôt **public** vide (sans README), par exemple `capstone-justice-rdc`.
Mettez-vous d'accord avec Joseph : un seul dépôt pour le groupe, les autres sont ajoutés comme *Collaborators*.

```bash
git init -b main
git add .
git status                                  # .env, secrets/ et terraform.tfvars ne doivent PAS apparaître
git ls-files | grep -E '(^|/)\.env$|secrets/|\.tfvars$|\.tfstate'   # ne doit rien afficher
git commit -m "Capstone Justice RDC : pipeline UCDP GED de bout en bout"
git remote add origin https://github.com/<compte>/capstone-justice-rdc.git
git push -u origin main
git log -p | grep -i private_key            # ne doit rien afficher
```

Sur GitHub, l'onglet *Actions* lance la CI (tests, Terraform, dbt, Docker). Attendez qu'elle soit verte.
Si une clé est partie par erreur : supprimez-la tout de suite dans *IAM > Comptes de service > Clés*, puis prévenez-moi.

### 16. Test du clone à partir de zéro **[Terminal]** (20 min)

C'est ce que fera le correcteur. Dans un autre dossier :

```bash
cd /tmp && git clone https://github.com/<compte>/capstone-justice-rdc.git test-clone && cd test-clone
cp ~/Documents/capstone-justice/.env .                       # vos valeurs
mkdir -p secrets && cp ~/Documents/capstone-justice/secrets/gcp-sa-key.json secrets/
make down -C ~/Documents/capstone-justice                    # libère le port 8080
make setup && make test && make up && make ingest
```

Tout doit passer sans retouche. Idéalement, David ou Joseph fait ce test sur sa propre machine.

### 17. Vidéo de 5 à 10 minutes **[À la main]** (1 h)

Enregistrement d'écran : sur Mac, `Cmd+Maj+5` > *Enregistrer l'écran entier*. Chaque membre parle de sa partie.

| Minute | Ce qu'on montre | Qui |
|---|---|---|
| 0 à 1 | le problème : où et quand frappent les violences contre les civils, pour qui (FONAREV, audiences foraines) | Benny |
| 1 à 2 | le schéma d'architecture du README | Joseph |
| 2 à 3 | `make infra` (ou sa capture), les datasets et le bucket dans la console | Joseph |
| 3 à 5 | Kestra : le flow, une exécution verte, les logs qualité, le Parquet dans GCS, la relance identique | David |
| 5 à 7 | dbt : le lineage, le schéma en étoile, les tests verts, la preuve des octets lus | Benny |
| 7 à 9 | le dashboard public, filtres en direct, 3 constats | David |
| 9 à 10 | limites (UCDP ne compte que les événements mortels) et suites possibles | Benny |

Mettez la vidéo sur YouTube en **non répertoriée** (ou Google Drive, lien public en lecture), collez le lien dans le README.

### 18. Remise **[À la main]** (vendredi avant 20 h)

- Dernier `git push` avec les liens du dashboard et de la vidéo dans le README.
- Envoyez le lien du dépôt par le canal indiqué par l'enseignant.
- Préparez les diapositives ([PLAN_DIAPOSITIVES.md](PLAN_DIAPOSITIVES.md)) et relisez
  [COMPRENDRE_ET_DEFENDRE.md](COMPRENDRE_ET_DEFENDRE.md) pour la soutenance de samedi.

### Après la soutenance

```bash
make down
make destroy          # supprime bucket, datasets et compte de service (tapez « yes »)
```

Puis supprimez le projet dans la console si vous n'en avez plus besoin. Gardez le dashboard tant que le jury peut le consulter.

---

## En cas de problème

| Symptôme | Cause probable | Solution |
|---|---|---|
| `make infra` : « API not enabled » ou « Service Usage » | APIs de base non activées | refaire la commande `gcloud services enable` de l'étape 5, attendre 1 minute |
| `make infra` : « bucket name not available » | nom déjà pris dans le monde | changer `GCS_BUCKET` dans `.env` |
| `make up` : « Kestra ne répond pas » | premier démarrage lent ou mémoire Docker trop faible | `docker compose logs kestra`, monter la mémoire à 4 Go et plus |
| Connexion Kestra refusée | mot de passe trop simple ou utilisateur sans « @ » | corriger `.env`, puis `docker compose down && make up` |
| `ingest_to_lake` : erreur 403 sur le bucket | clé d'un autre projet ou rôles pas encore propagés | attendre 2 minutes, vérifier `GCP_PROJECT_ID`, relancer |
| dbt : « Dataset not found in location » | `GCP_LOCATION` différent entre Terraform et dbt | garder la même valeur partout |
| UCDP indisponible | site momentanément en panne | télécharger `ged261-csv.zip` à la main, le copier dans `orchestration/scripts/`, puis `make ingest GED_SOURCE_URL=/opt/justice/scripts/ged261-csv.zip` (ce dossier est visible dans Kestra ; le zip n'est pas commité) |
