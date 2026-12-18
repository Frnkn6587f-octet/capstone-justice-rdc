terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 9.0"
    }
  }

  # État local (terraform.tfstate, jamais commité : voir .gitignore).
  # Pour un vrai projet d'équipe, on mettrait l'état dans un bucket GCS (backend "gcs").
}

provider "google" {
  project = var.project_id
  region  = var.region
}
