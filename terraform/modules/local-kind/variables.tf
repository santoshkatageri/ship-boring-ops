variable "cluster_name" {
  type = string
}

variable "worker_count" {
  type    = number
  default = 1
}

variable "node_image" {
  description = "kindest/node image; null uses the provider's default Kubernetes version."
  type        = string
  default     = null
}

variable "kubeconfig_path" {
  description = "Separate kubeconfig for this cluster. ~/.kube/config is not touched."
  type        = string
}
