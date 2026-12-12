terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
}
provider "aws" {
  region              = "ap-south-2"
  allowed_account_ids = [var.account_id]
}
module "foundation" {
  source             = "../../modules/aws-foundations"
  account_id         = var.account_id
  budget_alert_email = var.budget_alert_email
}
output "backends" {
  description = "S3 backend settings per cluster."
  value       = module.foundation.backends
}
output "state_role_arns" {
  description = "CI state-only roles."
  value       = module.foundation.state_role_arns
}
output "foundation_backend" {
  description = "S3 native-locking configuration for administrative foundation state."
  value       = module.foundation.foundation_backend
}
