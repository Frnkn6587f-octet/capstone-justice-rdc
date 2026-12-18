output "bucket_name" {
  description = "Bucket du Data Lake (à mettre dans GCS_BUCKET du .env)."
  value       = var.create_bucket ? google_storage_bucket.lake[0].name : null
}

output "bronze_uri" {
  description = "Chemin de la couche Bronze."
  value       = var.create_bucket ? "gs://${google_storage_bucket.lake[0].name}/bronze/ucdp_ged/" : null
}

output "datasets" {
  description = "Datasets BigQuery créés."
  value       = { for k, d in google_bigquery_dataset.layers : k => "${var.project_id}.${d.dataset_id}" }
}

output "bigquery_location" {
  description = "Emplacement des datasets (à mettre dans GCP_LOCATION du .env)."
  value       = var.location
}

output "service_account_email" {
  description = "Compte de service de Kestra et dbt (pour créer sa clé avec make key)."
  value       = google_service_account.pipeline.email
}
