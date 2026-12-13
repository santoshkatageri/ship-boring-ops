variable "account_id" {
  description = "Approved AWS account; supplied privately."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Supply the approved 12-digit AWS account ID."
  }
}

variable "name" {
  description = "Separate lifecycle/name for the disposable K3s validation stack."
  type        = string
  default     = "havcon-preprod-spike"
  validation {
    condition     = can(regex("^havcon-[a-z0-9-]{3,28}$", var.name))
    error_message = "Use a short havcon-prefixed name with lowercase letters, digits and hyphens."
  }
}

variable "admin_cidrs" {
  description = "Private owner input: narrow IPv4 API allowlist. SSH is not exposed."
  type        = set(string)
  validation {
    condition = length(var.admin_cidrs) > 0 && length(var.admin_cidrs) <= 5 && alltrue([
      for cidr in var.admin_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) >= 24 && tonumber(split("/", cidr)[1]) <= 32, false)
    ])
    error_message = "Supply one to five IPv4 CIDRs, /24 or narrower; public-wide ingress is prohibited."
  }
}

variable "vpc_cidr" {
  description = "Dedicated disposable VPC, separate from default VPCs and foundation resources."
  type        = string
  default     = "10.88.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && try(tonumber(split("/", var.vpc_cidr)[1]) == 16, false)
    error_message = "Use an IPv4 /16 for the validation VPC."
  }
}

variable "server_instance_type" {
  description = "Permanent ARM server. Four GiB is the default; the 2-GiB trim needs separate proof."
  type        = string
  default     = "t4g.medium"
  validation {
    condition     = contains(["t4g.small", "t4g.medium"], var.server_instance_type)
    error_message = "The approved permanent-server allowlist is t4g.small or t4g.medium."
  }
}

variable "worker_instance_types" {
  description = "ARM64, 2-vCPU, 4-GiB Spot alternatives; real type attributes are checked."
  type        = list(string)
  default     = ["t4g.medium", "c6g.large", "c7g.large"]
  validation {
    condition     = length(var.worker_instance_types) >= 2 && length(var.worker_instance_types) <= 3 && length(distinct(var.worker_instance_types)) == length(var.worker_instance_types) && alltrue([for t in var.worker_instance_types : contains(["t4g.medium", "c6g.large", "c7g.large"], t)])
    error_message = "Choose two or three distinct types from the same-shape ARM worker allowlist."
  }
}

variable "enable_backup" {
  description = "Create the S7 data-volume snapshot only after the operator stops K3s and syncs writes."
  type        = bool
  default     = false
}

variable "backup_quiesced" {
  description = "Operator attestation after the recorded stop-K3s/sync command succeeds."
  type        = bool
  default     = false
}

variable "enable_restore" {
  description = "S7 isolated restore server; requires backup and the Spot pool already at zero."
  type        = bool
  default     = false
  validation {
    condition     = !var.enable_restore || (var.enable_backup && var.backup_quiesced)
    error_message = "Restore requires enable_backup and backup_quiesced."
  }
}
