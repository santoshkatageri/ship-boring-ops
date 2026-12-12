output "bastion_ip" {
  value = aws_instance.bastion.public_ip
}

output "server" {
  value = { name = local.server, ip = aws_instance.server.private_ip }
}

output "agents" {
  value = [for a in local.agents : { name = a, ip = aws_instance.agent[a].private_ip }]
}

output "vpc_cidr" {
  value = var.vpc_cidr
}
