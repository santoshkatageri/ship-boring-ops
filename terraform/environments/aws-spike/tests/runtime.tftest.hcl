mock_provider "aws" {
  override_during = plan
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["ap-south-2a", "ap-south-2b"] }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-0123456789abcdef0", root_device_name = "/dev/sda1" }
  }
  mock_data "aws_ec2_instance_type" {
    defaults = { default_vcpus = 2, memory_size = 4096, supported_architectures = ["arm64"], burstable_performance_supported = false }
  }
  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:ap-south-2:123456789012:secret:offline-join-AbCdEf" }
  }
  mock_resource "aws_ebs_volume" {
    defaults = { id = "vol-0123456789abcdef0" }
  }
  mock_resource "aws_autoscaling_group" {
    defaults = { arn = "arn:aws:autoscaling:ap-south-2:123456789012:autoScalingGroup:offline:autoScalingGroupName/offline" }
  }
}

variables {
  account_id  = "123456789012"
  admin_cidrs = ["192.0.2.1/32"]
}

run "runtime_security_contract" {
  command = plan
  override_data {
    target = module.cluster.data.aws_ec2_instance_type.worker["t4g.medium"]
    values = { default_vcpus = 2, memory_size = 4096, supported_architectures = ["arm64"], burstable_performance_supported = true }
  }
  assert {
    condition     = module.cluster.guardrails.worker_credits["t4g.medium"][0].cpu_credits == "standard" && length(module.cluster.guardrails.worker_credits["c6g.large"]) == 0 && length(module.cluster.guardrails.worker_credits["c7g.large"]) == 0
    error_message = "Credit settings must apply only to burstable workers; standard mode avoids surplus-credit charges."
  }
  assert {
    condition     = length(module.cluster.guardrails.server_userdata) <= 21844 && alltrue([for data in values(module.cluster.guardrails.worker_userdata) : length(data) <= 21844])
    error_message = "Compressed user-data must fit EC2's 16-KiB limit before base64 encoding."
  }
  assert {
    condition     = module.cluster.guardrails.server_metadata.http_tokens == "required" && module.cluster.guardrails.server_metadata.http_put_response_hop_limit == 1 && module.cluster.guardrails.server_metadata.http_protocol_ipv6 == "disabled"
    error_message = "Server must require IMDSv2, hop limit one and IPv6 metadata disabled."
  }
  assert {
    condition     = alltrue([for metadata in values(module.cluster.guardrails.worker_metadata) : metadata.http_tokens == "required" && metadata.http_put_response_hop_limit == 1 && metadata.http_protocol_ipv6 == "disabled"])
    error_message = "Every worker launch template must retain metadata isolation settings."
  }
  assert {
    condition     = module.cluster.guardrails.server_encrypted && module.cluster.guardrails.data_encrypted && module.cluster.guardrails.worker_encrypted
    error_message = "All runtime disks must be encrypted."
  }
  assert {
    condition     = module.cluster.spot_group.min == 0 && module.cluster.spot_group.max == 2 && module.cluster.guardrails.workers_spot_only && module.cluster.guardrails.allocation == "capacity-optimized"
    error_message = "Workers must remain a zero-to-two capacity-optimized Spot pool."
  }
  assert {
    condition     = toset(module.cluster.guardrails.public_api_cidrs) == toset(["192.0.2.1/32"])
    error_message = "Public API ingress must exactly match the private allowlist."
  }
  assert {
    condition     = toset(keys(module.cluster.guardrails.bootstrap_policies)) == toset(["server", "agent"]) && alltrue([for policy in values(module.cluster.guardrails.bootstrap_policies) : length(jsondecode(policy).Statement) == 1 && jsondecode(policy).Statement[0].Resource == "arn:aws:secretsmanager:ap-south-2:123456789012:secret:offline-join-AbCdEf"])
    error_message = "Bootstrap access must target one runtime secret; restore must have no secret API access."
  }
  assert {
    condition     = toset(jsondecode(module.cluster.guardrails.bootstrap_policies.agent).Statement[0].Action) == toset(["secretsmanager:GetSecretValue"]) && toset(jsondecode(module.cluster.guardrails.bootstrap_policies.server).Statement[0].Action) == toset(["secretsmanager:GetSecretValue", "secretsmanager:PutSecretValue"])
    error_message = "Only the permanent server may publish agent bootstrap material."
  }
  assert {
    condition     = jsondecode(module.cluster.guardrails.autoscaler_policy).Statement[1].Resource == module.cluster.spot_group.arn && toset(jsondecode(module.cluster.guardrails.autoscaler_policy).Statement[1].Action) == toset(["autoscaling:SetDesiredCapacity", "autoscaling:TerminateInstanceInAutoScalingGroup"])
    error_message = "Autoscaler mutations must be scoped to this exact Spot group."
  }
  assert {
    condition     = module.cluster.restore == null
    error_message = "No restore server may launch in the default stage."
  }
}

run "wide_public_api_rejected" {
  command = plan
  module { source = "../../modules/aws-k3s" }
  variables { admin_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.admin_cidrs]
}

run "restore_without_backup_rejected" {
  command = plan
  module { source = "../../modules/aws-k3s" }
  variables { enable_restore = true }
  expect_failures = [var.enable_restore]
}

run "unquiesced_snapshot_rejected" {
  command = plan
  module { source = "../../modules/aws-k3s" }
  variables { enable_backup = true }
  expect_failures = [aws_ebs_snapshot.backup]
}

run "wrong_account_rejected" {
  command = plan
  module { source = "../../modules/aws-k3s" }
  variables { account_id = "999999999999" }
  expect_failures = [aws_vpc.this]
}
