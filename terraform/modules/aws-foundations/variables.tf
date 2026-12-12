variable "account_id" {
  description = "Owner-approved AWS account; real values stay outside Git."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Supply a 12-digit AWS account ID."
  }
}

variable "budget_alert_email" {
  description = "Owner-approved budget notification recipient."
  type        = string
  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.budget_alert_email))
    error_message = "Supply a budget notification email address."
  }
}
