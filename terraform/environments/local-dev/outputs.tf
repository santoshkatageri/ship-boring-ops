output "context" {
  value = module.cluster.context
}

output "kubeconfig" {
  value = module.cluster.kubeconfig_path
}

output "endpoint" {
  value = module.cluster.endpoint
}
