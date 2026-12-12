output "backends" {
  description = "Per-cluster S3 backend configuration, with Terraform native locking."
  value = { for env in local.environments : env => {
    bucket              = aws_s3_bucket.state[env].bucket
    key                 = "${env}/cluster.tfstate"
    region              = "ap-south-2"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = [var.account_id]
  } }
}

output "state_role_arns" {
  description = "Environment-specific CI state roles; no cloud deployment permissions."
  value       = { for env in local.environments : env => aws_iam_role.state[env].arn }
}

output "foundation_backend" {
  description = "Administrative foundation state; separate from CI cluster state keys."
  value = {
    bucket              = aws_s3_bucket.state["preprod"].bucket
    key                 = "foundations/aws.tfstate"
    region              = "ap-south-2"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = [var.account_id]
  }
}

output "trust_policies" {
  description = "Public trust documents for review and offline security checks."
  value       = local.trust
}

output "state_policies" {
  description = "State/lock permissions for review; no token or credentials."
  value       = { for env in local.environments : env => aws_iam_role_policy.state[env].policy }
}

output "storage_controls" {
  description = "Actual state storage controls exposed for review and plan assertions."
  value = { for env in local.environments : env => {
    versioning   = aws_s3_bucket_versioning.state[env].versioning_configuration[0].status
    public_block = aws_s3_bucket_public_access_block.state[env].block_public_acls && aws_s3_bucket_public_access_block.state[env].block_public_policy && aws_s3_bucket_public_access_block.state[env].ignore_public_acls && aws_s3_bucket_public_access_block.state[env].restrict_public_buckets
    ownership    = aws_s3_bucket_ownership_controls.state[env].rule[0].object_ownership
    encryption   = one(one(aws_s3_bucket_server_side_encryption_configuration.state[env].rule).apply_server_side_encryption_by_default).sse_algorithm
    tls_policy   = aws_s3_bucket_policy.tls[env].policy
  } }
}

output "budget_controls" {
  description = "Actual configured budget limit, credit treatment and alerts."
  value = {
    amount        = aws_budgets_budget.preprod.limit_amount
    credit        = aws_budgets_budget.preprod.cost_types[0].include_credit
    notifications = aws_budgets_budget.preprod.notification
  }
}
