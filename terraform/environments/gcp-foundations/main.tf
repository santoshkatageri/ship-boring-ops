terraform {
  required_version = ">= 1.10"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 8.12.0"
    }
  }
}
provider "google" {
  project = var.project_id
  region  = "us-central1"
}
data "google_project" "selected" {
  project_id = var.project_id
  lifecycle {
    postcondition {
      condition     = self.billing_account == var.billing_account_id
      error_message = "The selected project must be linked to the approved billing account before a budget is created."
    }
  }
}
module "foundation" {
  source             = "../../modules/gcp-foundations"
  project_id         = var.project_id
  project_number     = data.google_project.selected.number
  billing_account_id = var.billing_account_id
  budget_alert_email = var.budget_alert_email
}
output "workload_identity_provider" {
  description = "Canonical GitHub WIF provider identifier."
  value       = module.foundation.workload_identity_provider
}
output "service_account_email" {
  description = "Federated CI identity without project deployment grants."
  value       = module.foundation.service_account_email
}
