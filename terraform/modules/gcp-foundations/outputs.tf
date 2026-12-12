output "workload_identity_provider" {
  description = "Canonical provider name used as the default GitHub auth audience."
  value       = "${local.pool_name}/providers/github-main-mgmt"
}

output "service_account_email" {
  description = "Federated CI identity, with no deployment privileges granted yet."
  value       = google_service_account.ci.email
}

output "attribute_condition" {
  description = "Public CEL trust condition for security review."
  value       = local.condition
}

output "budget_name" {
  description = "Budget resource name for acceptance evidence after approval."
  value       = google_billing_budget.mgmt.name
}

output "budget_controls" {
  description = "Actual configured budget amount, project scope and credit handling."
  value = {
    amount           = google_billing_budget.mgmt.amount[0].specified_amount[0].units
    credit_treatment = google_billing_budget.mgmt.budget_filter[0].credit_types_treatment
    projects         = google_billing_budget.mgmt.budget_filter[0].projects
    thresholds       = google_billing_budget.mgmt.threshold_rules
  }
}
