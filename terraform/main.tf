# Infrastructure du groupe Justice : tout ce que le pipeline utilise est créé ici,
# sans aucun clic dans la console (critère « Cloud et IaC » du barème).

locals {
  apis = [
    "bigquery.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ]

  # Rôles du compte de service sur le projet (BigQuery)
  sa_project_roles = [
    "roles/bigquery.dataEditor", # créer et remplacer les tables (chargement brut, modèles dbt, BigQuery ML)
    "roles/bigquery.jobUser",    # lancer des requêtes et des chargements
  ]

  # Rôles des autres membres de l'équipe (dbt en local, Looker Studio)
  member_project_roles = [
    "roles/bigquery.dataEditor",
    "roles/bigquery.jobUser",
  ]

  member_role_pairs = {
    for pair in setproduct(var.team_members, local.member_project_roles) :
    "${pair[0]}|${pair[1]}" => { member = pair[0], role = pair[1] }
  }
}

# 1. Activer les API nécessaires
resource "google_project_service" "apis" {
  for_each = toset(local.apis)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false # ne pas couper l'API si on détruit l'infra
}

# 2. Data Lake : bucket GCS, couche Bronze
resource "google_storage_bucket" "lake" {
  count = var.create_bucket ? 1 : 0

  name                        = var.bucket_name
  location                    = var.location
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true       # droits gérés seulement par IAM, pas fichier par fichier
  public_access_prevention    = "enforced" # le lac n'est jamais public
  force_destroy               = var.force_destroy
  labels                      = var.labels

  depends_on = [google_project_service.apis]
}

# GCS n'a pas de vrais dossiers : un petit objet matérialise le préfixe bronze/
resource "google_storage_bucket_object" "bronze_prefix" {
  count = var.create_bucket ? 1 : 0

  bucket  = google_storage_bucket.lake[0].name
  name    = "bronze/README.txt"
  content = "Couche Bronze : fichiers Parquet bruts UCDP GED, un dossier par version (bronze/ucdp_ged/version=<v>/)."
}

# 3. Data Warehouse : datasets BigQuery raw, staging, marts
resource "google_bigquery_dataset" "layers" {
  for_each = var.datasets

  dataset_id                 = each.key
  friendly_name              = each.key
  description                = each.value
  location                   = var.location
  delete_contents_on_destroy = var.force_destroy
  labels                     = var.labels

  depends_on = [google_project_service.apis]
}

# 4. Compte de service pour Kestra et dbt (la clé JSON est créée avec gcloud, hors de Terraform,
#    pour qu'elle n'apparaisse jamais dans terraform.tfstate)
resource "google_service_account" "pipeline" {
  account_id   = var.service_account_id
  display_name = "Pipeline Justice RDC (Kestra + dbt)"
  description  = "Utilisé par les flows Kestra : écriture dans le Data Lake, chargement et transformations BigQuery."

  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "pipeline_bigquery" {
  for_each = toset(local.sa_project_roles)

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.pipeline.email}"
}

# Storage Object Admin seulement sur NOTRE bucket (moindre privilège), pas sur tout le projet
resource "google_storage_bucket_iam_member" "pipeline_lake" {
  count = var.create_bucket ? 1 : 0

  bucket = google_storage_bucket.lake[0].name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.pipeline.email}"
}

# 5. Accès des autres membres de l'équipe
resource "google_project_iam_member" "team_bigquery" {
  for_each = local.member_role_pairs

  project = var.project_id
  role    = each.value.role
  member  = each.value.member
}

resource "google_storage_bucket_iam_member" "team_lake_reader" {
  for_each = var.create_bucket ? toset(var.team_members) : toset([])

  bucket = google_storage_bucket.lake[0].name
  role   = "roles/storage.objectViewer"
  member = each.value
}
