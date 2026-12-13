# Disposable Phase 0 runtime. Never import foundation resources into this root.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
  backend "s3" {
    region       = "ap-south-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = "ap-south-2"
  allowed_account_ids = [var.account_id]
}

module "cluster" {
  source          = "../../modules/aws-k3s"
  account_id      = var.account_id
  admin_cidrs     = var.admin_cidrs
  enable_backup   = var.enable_backup
  backup_quiesced = var.backup_quiesced
  enable_restore  = var.enable_restore
}

variable "account_id" {
  description = "Approved account ID, supplied through private owner inputs."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Supply the approved 12-digit AWS account ID."
  }
}
variable "admin_cidrs" {
  description = "Private narrow API allowlist; validated again by the module."
  type        = set(string)
}
variable "enable_backup" {
  description = "S7 second stage only, after the stop/sync checkpoint."
  type        = bool
  default     = false
}
variable "backup_quiesced" {
  description = "Operator attestation backed by recorded SSM stop/sync evidence."
  type        = bool
  default     = false
}
variable "enable_restore" {
  description = "S7 isolated restore, with original K3s stopped and no Spot workers."
  type        = bool
  default     = false
}

output "server" { value = module.cluster.server }
output "spot_group" { value = module.cluster.spot_group }
output "restore" { value = module.cluster.restore }
