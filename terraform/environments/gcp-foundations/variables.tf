variable "project_id" {
  description = "Existing owner-approved GCP management project ID."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "Supply a valid GCP project ID."
  }
}

variable "billing_account_id" {
  description = "Owner-approved billing account, with USD currency confirmed."
  type        = string
  validation {
    condition     = can(regex("^[A-Fa-f0-9]{6}-[A-Fa-f0-9]{6}-[A-Fa-f0-9]{6}$", var.billing_account_id))
    error_message = "Supply a billing account in XXXXXX-XXXXXX-XXXXXX form."
  }
}

variable "budget_alert_email" {
  description = "Owner-approved budget email recipient; verification may be required."
  type        = string
  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.budget_alert_email))
    error_message = "Supply a budget notification email address."
  }
}
