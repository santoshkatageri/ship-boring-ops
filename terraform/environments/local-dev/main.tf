# Local dev: a kind cluster in OrbStack's Docker. Terraform owns the cluster;
# the Ansible roles in ../../../ansible are for the EC2 targets only.
terraform {
  required_version = ">= 1.6"
  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "~> 0.13"
    }
  }
}

provider "kind" {}

module "cluster" {
  source = "../../modules/local-kind"

  cluster_name    = var.env_name
  worker_count    = var.worker_count
  node_image      = var.node_image
  kubeconfig_path = "~/.kube/${var.env_name}.yaml"
}
