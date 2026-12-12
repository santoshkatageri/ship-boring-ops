terraform {
  required_version = ">= 1.10"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 8.12.0"
    }
  }
}

locals {
  labels = {
    project      = "havcon"
    env          = "mgmt"
    owner        = "santoshkatageri"
    "managed-by" = "terraform"
  }
  attribution = "project=havcon env=mgmt owner=santoshkatageri managed-by=terraform"
  pool_id     = "havcon-mgmt-github"
  pool_name   = "projects/${var.project_number}/locations/global/workloadIdentityPools/${local.pool_id}"
  # Numeric IDs prevent a renamed/deleted repository name from being reused.
  condition = join(" && ", [
    "assertion.repository == 'santoshkatageri/ship-boring-ops'",
    "assertion.repository_id == '1489582095'",
    "assertion.repository_owner_id == '20514511'",
    "assertion.sub == 'repo:santoshkatageri/ship-boring-ops:environment:mgmt'",
    "assertion.ref == 'refs/heads/main'"
  ])
}

resource "google_project_service" "foundation" {
  for_each = toset([
    "iam.googleapis.com", "iamcredentials.googleapis.com", "sts.googleapis.com",
    "cloudresourcemanager.googleapis.com", "billingbudgets.googleapis.com", "monitoring.googleapis.com"
  ])
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = local.pool_id
  display_name              = "havcon-mgmt-github"
  description               = local.attribution
  depends_on                = [google_project_service.foundation]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-main-mgmt"
  display_name                       = "havcon-mgmt-github-main"
  description                        = local.attribution
  attribute_condition                = local.condition
  attribute_mapping = {
    "google.subject"                = "assertion.sub"
    "attribute.repository"          = "assertion.repository"
    "attribute.repository_id"       = "assertion.repository_id"
    "attribute.repository_owner_id" = "assertion.repository_owner_id"
    "attribute.ref"                 = "assertion.ref"
  }
  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "ci" {
  project      = var.project_id
  account_id   = "havcon-mgmt-terraform"
  display_name = "Havcon mgmt Terraform identity"
  description  = local.attribution
  depends_on   = [google_project_service.foundation]
}

resource "google_service_account_iam_member" "github" {
  service_account_id = google_service_account.ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.pool_name}/attribute.repository_id/1489582095"
  depends_on         = [google_iam_workload_identity_pool_provider.github]
}

# No project-wide deployment role or service-account key is created.
resource "google_monitoring_notification_channel" "budget" {
  project      = var.project_id
  display_name = "havcon-mgmt-budget-email"
  description  = local.attribution
  type         = "email"
  labels       = { email_address = var.budget_alert_email }
  user_labels  = local.labels
  enabled      = true
  depends_on   = [google_project_service.foundation]
}

resource "google_billing_budget" "mgmt" {
  billing_account = var.billing_account_id
  display_name    = "havcon-mgmt-monthly-managed-by-terraform"
  budget_filter {
    projects               = ["projects/${var.project_number}"]
    calendar_period        = "MONTH"
    credit_types_treatment = "EXCLUDE_ALL_CREDITS"
  }
  amount {
    specified_amount {
      currency_code = "USD"
      units         = "100"
    }
  }
  dynamic "threshold_rules" {
    for_each = { actual50 = 0.5, actual70 = 0.7, actual90 = 0.9, forecast90 = 0.9 }
    content {
      threshold_percent = threshold_rules.value
      spend_basis       = startswith(threshold_rules.key, "forecast") ? "FORECASTED_SPEND" : "CURRENT_SPEND"
    }
  }
  all_updates_rule {
    monitoring_notification_channels = [google_monitoring_notification_channel.budget.name]
    disable_default_iam_recipients   = false
  }
  depends_on = [google_project_service.foundation]
}
