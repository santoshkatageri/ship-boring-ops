mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number          = "123456789012"
      billing_account = "AAAAAA-BBBBBB-CCCCCC"
    }
  }
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/phase1-example/serviceAccounts/havcon-mgmt-terraform@phase1-example.iam.gserviceaccount.com"
      email = "havcon-mgmt-terraform@phase1-example.iam.gserviceaccount.com"
    }
  }
}

variables {
  project_id         = "phase1-example"
  billing_account_id = "AAAAAA-BBBBBB-CCCCCC"
  budget_alert_email = "ops@example.invalid"
}

run "repository_environment_and_main_required" {
  command = plan
  assert {
    condition     = module.foundation.budget_controls.amount == "100" && module.foundation.budget_controls.credit_treatment == "EXCLUDE_ALL_CREDITS" && length(module.foundation.budget_controls.thresholds) == 4
    error_message = "Budget must alert against $100 gross spend with actual/forecast thresholds."
  }
  assert {
    condition     = module.foundation.attribute_condition == "assertion.repository == 'santoshkatageri/ship-boring-ops' && assertion.repository_id == '1489582095' && assertion.repository_owner_id == '20514511' && assertion.sub == 'repo:santoshkatageri/ship-boring-ops:environment:mgmt' && assertion.ref == 'refs/heads/main'"
    error_message = "No alternate disjunction or weakened identity gate may be appended."
  }
  assert {
    condition     = sort([for alert in module.foundation.budget_controls.thresholds : "${alert.spend_basis}:${alert.threshold_percent}"]) == tolist(["CURRENT_SPEND:0.5", "CURRENT_SPEND:0.7", "CURRENT_SPEND:0.9", "FORECASTED_SPEND:0.9"]) && length(module.foundation.budget_controls.projects) == 1 && contains(module.foundation.budget_controls.projects, "projects/123456789012")
    error_message = "Budget thresholds and project scope must match the management project."
  }
  assert {
    condition     = strcontains(module.foundation.attribute_condition, "assertion.repository_id == '1489582095'") && strcontains(module.foundation.attribute_condition, "assertion.repository_owner_id == '20514511'")
    error_message = "GCP trust must pin non-reusable repository and owner numeric IDs."
  }
  assert {
    condition     = strcontains(module.foundation.attribute_condition, "assertion.sub == 'repo:santoshkatageri/ship-boring-ops:environment:mgmt'") && strcontains(module.foundation.attribute_condition, "assertion.ref == 'refs/heads/main'")
    error_message = "Wrong environments and branches must not match GCP trust."
  }
  assert {
    condition     = startswith(output.workload_identity_provider, "projects/123456789012/")
    error_message = "The provider must use the looked-up project number."
  }
}

run "invalid_project_rejected" {
  command = plan
  variables {
    project_id = "INVALID"
  }
  expect_failures = [var.project_id]
}

run "mismatched_billing_account_rejected" {
  command = plan
  override_data {
    target = data.google_project.selected
    values = {
      number          = "123456789012"
      billing_account = "DDDDDD-EEEEEE-FFFFFF"
    }
  }
  expect_failures = [data.google_project.selected]
}
