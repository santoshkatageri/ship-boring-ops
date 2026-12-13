output "server" {
  description = "Non-secret connection coordinates; administer through SSM."
  value = {
    instance_id    = aws_instance.server.id
    api_endpoint   = "https://${aws_instance.server.public_ip}:6443"
    data_volume_id = aws_ebs_volume.server_data.id
  }
}
output "spot_group" {
  description = "Cloud-side Spot bounds and node shape; CA owns desired capacity."
  value = {
    name         = aws_autoscaling_group.spot.name
    arn          = aws_autoscaling_group.spot.arn
    min          = aws_autoscaling_group.spot.min_size
    max          = aws_autoscaling_group.spot.max_size
    worker_types = var.worker_instance_types
  }
}
output "restore" {
  description = "Optional isolated restore probe coordinates."
  value = var.enable_restore ? {
    instance_id = aws_instance.restore[0].id
    snapshot_id = aws_ebs_snapshot.backup[0].id
  } : null
}
output "guardrails" {
  description = "Actual resource settings for offline security assertions."
  value = {
    server_metadata    = aws_instance.server.metadata_options[0]
    worker_metadata    = { for t, template in aws_launch_template.spot : t => template.metadata_options[0] }
    server_encrypted   = aws_instance.server.root_block_device[0].encrypted
    data_encrypted     = aws_ebs_volume.server_data.encrypted
    public_api_cidrs   = [for rule in aws_vpc_security_group_ingress_rule.api_admin : rule.cidr_ipv4]
    bootstrap_policies = { for role, policy in aws_iam_role_policy.bootstrap : role => policy.policy }
    autoscaler_policy  = aws_iam_role_policy.autoscaler.policy
    tags               = local.tags
    workers_spot_only  = aws_autoscaling_group.spot.mixed_instances_policy[0].instances_distribution[0].on_demand_percentage_above_base_capacity == 0
    worker_encrypted   = alltrue([for template in aws_launch_template.spot : template.block_device_mappings[0].ebs[0].encrypted])
    worker_credits     = { for t, template in aws_launch_template.spot : t => template.credit_specification }
    worker_userdata    = { for t, template in aws_launch_template.spot : t => template.user_data }
    server_userdata    = aws_instance.server.user_data_base64
    allocation         = aws_autoscaling_group.spot.mixed_instances_policy[0].instances_distribution[0].spot_allocation_strategy
  }
}
