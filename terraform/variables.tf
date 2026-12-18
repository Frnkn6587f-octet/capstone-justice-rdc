variable "project_id" {
  description = "ID du projet Google Cloud (ex. justice-rdc-1234)."
  type        = string
}

variable "location" {
  description = "Emplacement des datasets BigQuery et du bucket (EU, US ou une région comme europe-west1). Doit être le même que GCP_LOCATION dans .env."
  type        = string
  default     = "EU"
}

variable "region" {
  description = "Région par défaut du fournisseur Google (utilisée seulement pour les ressources régionales)."
  type        = string
  default     = "europe-west1"
}

variable "bucket_name" {
  description = "Nom du bucket du Data Lake, unique au monde (ex. justice-rdc-lake-1234)."
  type        = string
}

variable "create_bucket" {
  description = "false pour le plan B (BigQuery Sandbox sans facturation : Cloud Storage n'y est pas disponible)."
  type        = bool
  default     = true
}

variable "datasets" {
  description = "Datasets BigQuery des couches du Data Warehouse."
  type        = map(string)
  default = {
    raw     = "Couche brute : table ged_events chargée par Kestra depuis le Parquet du Data Lake."
    staging = "Couche Silver : vues de nettoyage dbt (stg_)."
    marts   = "Couche Gold : schéma en étoile (fact_, dim_) et tables du dashboard (mart_)."
  }
}

variable "service_account_id" {
  description = "Identifiant du compte de service utilisé par Kestra et dbt."
  type        = string
  default     = "kestra-dbt"
}

variable "team_members" {
  description = "Comptes Google des autres membres, au format \"user:adresse@gmail.com\". Ils reçoivent l'accès BigQuery et la lecture du bucket."
  type        = list(string)
  default     = []
}

variable "force_destroy" {
  description = "Autorise terraform destroy à supprimer le bucket et les datasets même s'ils contiennent des données (pratique pour un projet de cours)."
  type        = bool
  default     = true
}

variable "labels" {
  description = "Étiquettes ajoutées aux ressources (suivi des coûts)."
  type        = map(string)
  default = {
    projet = "capstone-justice"
    equipe = "groupe-6"
  }
}
