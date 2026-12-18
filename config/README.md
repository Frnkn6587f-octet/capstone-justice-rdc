# config/

Ce dossier existe pour suivre l'arborescence standard du guide. Dans notre projet, la configuration est volontairement
regroupée à trois endroits, pour qu'il n'y ait qu'une seule source de vérité :

| Quoi | Où | Commité ? |
|---|---|---|
| Valeurs propres à chaque machine (projet GCP, bucket, mots de passe Kestra) | `.env` (modèle : `.env.example`) | non (`.env` est ignoré) |
| Configuration de Kestra (base Postgres, stockage, authentification) | variable `KESTRA_CONFIGURATION` dans `docker-compose.yml`, alimentée par `.env` | oui, sans secret |
| Paramètres des données (code pays 490, fenêtre de récurrence, horizon de prévision) | `vars` de `dbt/dbt_project.yml` | oui |
| Adresses des membres de l'équipe pour l'IAM | `terraform/terraform.tfvars` (modèle : `terraform.tfvars.example`) | non |

La clé du compte de service est rangée dans `secrets/` (ignoré par Git) et n'apparaît dans aucun fichier commité.
