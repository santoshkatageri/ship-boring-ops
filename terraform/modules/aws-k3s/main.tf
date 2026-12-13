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
  region = "ap-south-2"
  tags = {
    project      = "havcon"
    env          = "preprod"
    owner        = "santoshkatageri"
    "managed-by" = "terraform"
    purpose      = "phase0-validation"
    stack        = var.name
  }
  zones = slice(data.aws_availability_zones.available.names, 0, 2)
  bootstrap_common = {
    region          = local.region
    secret_arn      = aws_secretsmanager_secret.join.arn
    k3s_version     = "v1.36.7+k3s1"
    k3s_binary_sha  = "07c1f431b6fb6a809092a530fe3050215592b6a853f1918b8273dcfc9406b21b"
    k3s_install_sha = "46177d4c99440b4c0311b67233823a8e8a2fc09693f6c89af1a7161e152fbfad"
    aws_cli_version = "2.37.9"
    aws_cli_sha     = "e7d2cca3622af4765871fe9ce7eeed03acd09dca10a99ebc46e92f79d78765c0"
    cluster_name    = var.name
  }
  controllers = replace(file("${path.module}/templates/controllers.yaml"), "HAVCON_CLUSTER_NAME", var.name)
  payload = {
    bootstrap_b64   = filebase64("${path.module}/templates/bootstrap.sh")
    controllers_b64 = base64encode(local.controllers)
  }
}

data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}
data "aws_ssm_parameter" "ubuntu" {
  name            = "/aws/service/canonical/ubuntu/server/24.04/stable/current/arm64/hvm/ebs-gp3/ami-id"
  with_decryption = false
}
data "aws_ami" "ubuntu" {
  owners = ["099720109477"]
  filter {
    name   = "image-id"
    values = [nonsensitive(data.aws_ssm_parameter.ubuntu.value)]
  }
  filter {
    name   = "architecture"
    values = ["arm64"]
  }
}
data "aws_ec2_instance_type" "worker" {
  for_each      = toset(var.worker_instance_types)
  instance_type = each.value
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = var.name })
  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.account_id
      error_message = "AWS credentials belong to a different account."
    }
  }
}
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = local.tags
}
resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  availability_zone       = local.zones[count.index]
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  map_public_ip_on_launch = true
  tags                    = merge(local.tags, { Name = "${var.name}-${count.index}" })
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
  tags = local.tags
}
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_security_group" "nodes" {
  name_prefix = "${var.name}-nodes-"
  description = "K3s internal traffic and owner-allowlisted API; SSM administration"
  vpc_id      = aws_vpc.this.id
  tags        = local.tags
}
resource "aws_vpc_security_group_ingress_rule" "api_admin" {
  for_each          = var.admin_cidrs
  security_group_id = aws_security_group.nodes.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 6443
  to_port           = 6443
  tags              = local.tags
}
resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each = {
    api     = { protocol = "tcp", port = 6443 }
    kubelet = { protocol = "tcp", port = 10250 }
    vxlan   = { protocol = "udp", port = 8472 }
  }
  security_group_id            = aws_security_group.nodes.id
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = each.value.protocol
  from_port                    = each.value.port
  to_port                      = each.value.port
  tags                         = local.tags
}
resource "aws_vpc_security_group_egress_rule" "nodes" {
  security_group_id = aws_security_group.nodes.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  tags              = local.tags
}

# Terraform owns secret metadata only. The server generates and publishes its
# join value at runtime; the value never enters Terraform user-data or state.
resource "aws_secretsmanager_secret" "join" {
  name_prefix             = "${var.name}-join-"
  description             = "Disposable K3s bootstrap material generated on the server"
  recovery_window_in_days = 0
  tags                    = local.tags
}
resource "aws_iam_role" "node" {
  for_each    = toset(["server", "agent", "restore"])
  name_prefix = "${var.name}-${each.key}-"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
  tags = local.tags
}
resource "aws_iam_instance_profile" "node" {
  for_each    = aws_iam_role.node
  name_prefix = "${var.name}-${each.key}-"
  role        = each.value.name
  tags        = local.tags
}
resource "aws_iam_role_policy_attachment" "ssm" {
  for_each   = aws_iam_role.node
  role       = each.value.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
resource "aws_iam_role_policy" "bootstrap" {
  for_each = { for key, role in aws_iam_role.node : key => role if key != "restore" }
  name     = "one-cluster-bootstrap"
  role     = each.value.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = each.key == "server" ? ["secretsmanager:GetSecretValue", "secretsmanager:PutSecretValue"] : ["secretsmanager:GetSecretValue"]
      Resource = aws_secretsmanager_secret.join.arn
    }]
  })
}
resource "aws_ebs_volume" "server_data" {
  availability_zone = local.zones[0]
  size              = 30
  type              = "gp3"
  encrypted         = true
  tags              = merge(local.tags, { Name = "${var.name}-data" })
}
resource "aws_instance" "server" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.server_instance_type
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nodes.id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.node["server"].name
  user_data_replace_on_change = true
  user_data_base64 = base64gzip(templatefile("${path.module}/templates/cloud-init.sh.tftpl", merge(local.payload, {
    config_b64 = base64encode(jsonencode(merge(local.bootstrap_common, { role = "server", data_volume_id = aws_ebs_volume.server_data.id })))
  })))
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    http_protocol_ipv6          = "disabled"
    instance_metadata_tags      = "disabled"
  }
  credit_specification {
    cpu_credits = "standard"
  }
  root_block_device {
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
    tags                  = local.tags
  }
  tags       = merge(local.tags, { Name = "${var.name}-server", role = "server" })
  depends_on = [aws_iam_role_policy.bootstrap, aws_iam_role_policy_attachment.ssm, aws_route_table_association.public]
}
resource "aws_volume_attachment" "server_data" {
  device_name                    = "/dev/sdf"
  volume_id                      = aws_ebs_volume.server_data.id
  instance_id                    = aws_instance.server.id
  stop_instance_before_detaching = true
}
resource "aws_launch_template" "spot" {
  for_each      = toset(var.worker_instance_types)
  name_prefix   = "${var.name}-${each.key}-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = each.key
  user_data = base64gzip(templatefile("${path.module}/templates/cloud-init.sh.tftpl", merge(local.payload, {
    config_b64 = base64encode(jsonencode(merge(local.bootstrap_common, { role = "agent", data_volume_id = "" })))
  })))
  iam_instance_profile {
    name = aws_iam_instance_profile.node["agent"].name
  }
  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.nodes.id]
  }
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    http_protocol_ipv6          = "disabled"
    instance_metadata_tags      = "disabled"
  }
  dynamic "credit_specification" {
    for_each = data.aws_ec2_instance_type.worker[each.key].burstable_performance_supported ? [true] : []
    content { cpu_credits = "standard" }
  }
  block_device_mappings {
    device_name = data.aws_ami.ubuntu.root_device_name
    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }
  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume"])
    content {
      resource_type = tag_specifications.value
      tags          = merge(local.tags, { role = "agent" })
    }
  }
  tags = local.tags
}
resource "aws_autoscaling_group" "spot" {
  name_prefix               = "${var.name}-spot-"
  min_size                  = 0
  max_size                  = 2
  desired_capacity          = 0
  vpc_zone_identifier       = aws_subnet.public[*].id
  health_check_type         = "EC2"
  health_check_grace_period = 300
  suspended_processes       = ["AZRebalance"]
  wait_for_capacity_timeout = "0"
  mixed_instances_policy {
    instances_distribution {
      on_demand_base_capacity                  = 0
      on_demand_percentage_above_base_capacity = 0
      spot_allocation_strategy                 = "capacity-optimized"
    }
    launch_template {
      launch_template_specification {
        launch_template_id = aws_launch_template.spot[var.worker_instance_types[0]].id
        version            = tostring(aws_launch_template.spot[var.worker_instance_types[0]].latest_version)
      }
      dynamic "override" {
        for_each = var.worker_instance_types
        content {
          instance_type = override.value
          launch_template_specification {
            launch_template_id = aws_launch_template.spot[override.value].id
            version            = tostring(aws_launch_template.spot[override.value].latest_version)
          }
        }
      }
    }
  }
  dynamic "tag" {
    for_each = merge(local.tags, {
      "k8s.io/cluster-autoscaler/enabled"                      = "true"
      "k8s.io/cluster-autoscaler/${var.name}"                  = "owned"
      "k8s.io/cluster-autoscaler/node-template/label/capacity" = "spot"
      "k8s.io/cluster-autoscaler/node-template/taint/spot"     = "true:NoSchedule"
    })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
  lifecycle {
    ignore_changes = [desired_capacity]
    precondition {
      condition     = alltrue([for t in data.aws_ec2_instance_type.worker : t.default_vcpus == 2 && t.memory_size == 4096 && contains(t.supported_architectures, "arm64")])
      error_message = "All Spot alternatives must have two vCPUs, 4 GiB RAM and ARM64 architecture."
    }
  }
  depends_on = [aws_iam_role_policy.bootstrap, aws_iam_role_policy_attachment.ssm]
}
resource "aws_iam_role_policy" "autoscaler" {
  name = "one-spot-group-autoscaler"
  role = aws_iam_role.node["server"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["autoscaling:DescribeAutoScalingGroups", "autoscaling:DescribeAutoScalingInstances", "autoscaling:DescribeLaunchConfigurations", "autoscaling:DescribeScalingActivities", "autoscaling:DescribeTags", "ec2:DescribeImages", "ec2:DescribeInstanceTypes", "ec2:DescribeLaunchTemplateVersions", "ec2:GetInstanceTypesFromInstanceRequirements"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["autoscaling:SetDesiredCapacity", "autoscaling:TerminateInstanceInAutoScalingGroup"]
        Resource = aws_autoscaling_group.spot.arn
      }
    ]
  })
}

# Backup/restore is an explicit second stage, never a live-volume snapshot by default.
resource "aws_ebs_snapshot" "backup" {
  count       = var.enable_backup ? 1 : 0
  volume_id   = aws_ebs_volume.server_data.id
  description = "Quiesced K3s validation data"
  tags        = local.tags
  lifecycle {
    precondition {
      condition     = var.backup_quiesced && aws_autoscaling_group.spot.desired_capacity == 0
      error_message = "Record a successful K3s stop/sync and return the Spot group to zero before backup."
    }
  }
}
data "aws_vpc" "restore_default" {
  count   = var.enable_restore ? 1 : 0
  default = true
}
data "aws_subnet" "restore_default" {
  count             = var.enable_restore ? 1 : 0
  vpc_id            = data.aws_vpc.restore_default[0].id
  availability_zone = local.zones[0]
  default_for_az    = true
}
resource "aws_security_group" "restore" {
  count       = var.enable_restore ? 1 : 0
  name_prefix = "${var.name}-restore-"
  description = "Isolated S7 restore; existing default VPC is never managed or destroyed"
  vpc_id      = data.aws_vpc.restore_default[0].id
  tags        = local.tags
}
resource "aws_vpc_security_group_ingress_rule" "restore_api" {
  for_each          = var.enable_restore ? var.admin_cidrs : toset([])
  security_group_id = aws_security_group.restore[0].id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 6443
  to_port           = 6443
  tags              = local.tags
}
resource "aws_vpc_security_group_egress_rule" "restore" {
  count             = var.enable_restore ? 1 : 0
  security_group_id = aws_security_group.restore[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  tags              = local.tags
}
resource "aws_ebs_volume" "restore" {
  count             = var.enable_restore ? 1 : 0
  availability_zone = local.zones[0]
  type              = "gp3"
  encrypted         = true
  snapshot_id       = try(aws_ebs_snapshot.backup[0].id, null)
  tags              = merge(local.tags, { Name = "${var.name}-restore-data" })
}
resource "aws_instance" "restore" {
  count                       = var.enable_restore ? 1 : 0
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.server_instance_type
  subnet_id                   = data.aws_subnet.restore_default[0].id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.restore[0].id]
  iam_instance_profile        = aws_iam_instance_profile.node["restore"].name
  user_data_base64 = base64gzip(templatefile("${path.module}/templates/cloud-init.sh.tftpl", merge(local.payload, {
    config_b64 = base64encode(jsonencode(merge(local.bootstrap_common, { role = "restore", data_volume_id = aws_ebs_volume.restore[0].id })))
  })))
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    http_protocol_ipv6          = "disabled"
  }
  credit_specification { cpu_credits = "standard" }
  root_block_device {
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
    tags                  = local.tags
  }
  tags = merge(local.tags, { Name = "${var.name}-restore", role = "restore" })
  lifecycle {
    precondition {
      condition     = var.enable_backup && var.backup_quiesced && aws_autoscaling_group.spot.desired_capacity == 0
      error_message = "Restore requires the quiesced backup stage and zero Spot workers."
    }
  }
  depends_on = [aws_iam_role_policy.bootstrap, aws_iam_role_policy_attachment.ssm]
}
resource "aws_volume_attachment" "restore" {
  count                          = var.enable_restore ? 1 : 0
  device_name                    = "/dev/sdf"
  volume_id                      = aws_ebs_volume.restore[0].id
  instance_id                    = aws_instance.restore[0].id
  stop_instance_before_detaching = true
}
