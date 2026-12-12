output "bastion_ip" {
  value = module.cluster.bastion_ip
}

output "server" {
  value = module.cluster.server
}

output "inventory" {
  value = abspath(local_file.inventory.filename)
}
