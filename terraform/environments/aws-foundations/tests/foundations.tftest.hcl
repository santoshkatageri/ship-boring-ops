mock_provider "aws" {}

variables {
  account_id         = "123456789012"
  budget_alert_email = "ops@example.invalid"
}

run "state_and_trust_contract" {
  command = plan
  assert {
    condition     = alltrue([for control in values(module.foundation.storage_controls) : control.versioning == "Enabled" && control.public_block && control.ownership == "BucketOwnerEnforced" && control.encryption == "AES256"])
    error_message = "Every state bucket must be versioned, private and ACL-disabled."
  }
  assert {
    condition     = module.foundation.budget_controls.amount == "50" && !module.foundation.budget_controls.credit && length(module.foundation.budget_controls.notifications) == 4
    error_message = "The budget must be $50 before credits, with actual and forecast alerts."
  }
  assert {
    condition     = sort([for alert in module.foundation.budget_controls.notifications : "${alert.notification_type}:${alert.threshold}"]) == tolist(["ACTUAL:25", "ACTUAL:35", "ACTUAL:45", "FORECASTED:45"])
    error_message = "Budget alerts must use the reviewed actual/forecast thresholds."
  }
  assert {
    condition     = alltrue([for policy in values(module.foundation.state_policies) : alltrue([for statement in jsondecode(policy).Statement : !contains(statement.Action, "*") && !strcontains(statement.Resource, "*")])])
    error_message = "State roles must not gain wildcard actions or resources."
  }
  assert {
    condition     = module.foundation.backends.mgmt.bucket != module.foundation.backends.preprod.bucket && module.foundation.backends.mgmt.use_lockfile && module.foundation.backends.preprod.use_lockfile
    error_message = "Clusters must have separate, locked state storage."
  }
  assert {
    condition     = jsondecode(module.foundation.trust_policies.preprod).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:santoshkatageri/ship-boring-ops:environment:preprod"
    error_message = "Preprod trust must pin the repository and environment without a wildcard."
  }
  assert {
    condition     = jsondecode(module.foundation.trust_policies.mgmt).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:santoshkatageri/ship-boring-ops:environment:mgmt"
    error_message = "Management state must have its own OIDC trust."
  }
  assert {
    condition     = jsondecode(module.foundation.trust_policies.mgmt).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "An unexpected audience must not be trusted."
  }
  assert {
    condition     = !strcontains(module.foundation.state_policies.mgmt, "havcon-preprod-tfstate") && !strcontains(module.foundation.state_policies.preprod, "havcon-mgmt-tfstate")
    error_message = "A cluster's state role must not grant another cluster's state."
  }
  assert {
    condition     = alltrue([for policy in values(module.foundation.state_policies) : !strcontains(policy, "ec2:") && !strcontains(policy, "iam:") && !strcontains(policy, "s3:*")])
    error_message = "State access must not become a general deployment role."
  }
}

run "invalid_account_rejected" {
  command = plan
  variables {
    account_id = "not-an-account"
  }
  expect_failures = [var.account_id]
}
