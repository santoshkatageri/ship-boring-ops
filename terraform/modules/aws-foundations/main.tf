terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }
}

locals {
  environments = toset(["mgmt", "preprod"])
  tags = {
    project      = "havcon"
    env          = "preprod"
    owner        = "santoshkatageri"
    "managed-by" = "terraform"
  }
  trust = { for env in local.environments : env => jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRoleWithWebIdentity"
      Principal = {
        Federated = "arn:aws:iam::${var.account_id}:oidc-provider/token.actions.githubusercontent.com"
      }
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:santoshkatageri/ship-boring-ops:environment:${env}"
        }
      }
    }]
  }) }
}

resource "aws_s3_bucket" "state" {
  for_each      = local.environments
  bucket        = "havcon-${each.key}-tfstate-${var.account_id}"
  force_destroy = false
  tags          = merge(local.tags, { env = each.key })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  for_each = local.environments
  bucket   = aws_s3_bucket.state[each.key].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  for_each = local.environments
  bucket   = aws_s3_bucket.state[each.key].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  for_each                = local.environments
  bucket                  = aws_s3_bucket.state[each.key].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  for_each = local.environments
  bucket   = aws_s3_bucket.state[each.key].id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_policy" "tls" {
  for_each = local.environments
  bucket   = aws_s3_bucket.state[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource = [
        "arn:aws:s3:::${aws_s3_bucket.state[each.key].bucket}",
        "arn:aws:s3:::${aws_s3_bucket.state[each.key].bucket}/*"
      ]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  tags           = local.tags
}

resource "aws_iam_role" "state" {
  for_each             = local.environments
  name                 = "havcon-${each.key}-tfstate"
  assume_role_policy   = local.trust[each.key]
  max_session_duration = 3600
  tags                 = merge(local.tags, { env = each.key })
  depends_on           = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy" "state" {
  for_each = local.environments
  name     = "one-environment-state-only"
  role     = aws_iam_role.state[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:aws:s3:::${aws_s3_bucket.state[each.key].bucket}"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "arn:aws:s3:::${aws_s3_bucket.state[each.key].bucket}/${each.key}/cluster.tfstate"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "arn:aws:s3:::${aws_s3_bucket.state[each.key].bucket}/${each.key}/cluster.tfstate.tflock"
      }
    ]
  })
}

resource "aws_budgets_budget" "preprod" {
  account_id   = var.account_id
  name         = "havcon-preprod-monthly"
  budget_type  = "COST"
  limit_amount = "50"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  tags         = local.tags
  cost_types {
    include_credit = false
    include_refund = false
  }
  dynamic "notification" {
    for_each = { actual25 = 25, actual35 = 35, actual45 = 45, forecast45 = 45 }
    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = startswith(notification.key, "forecast") ? "FORECASTED" : "ACTUAL"
      threshold_type             = "ABSOLUTE_VALUE"
      threshold                  = notification.value
      subscriber_email_addresses = [var.budget_alert_email]
    }
  }
}
