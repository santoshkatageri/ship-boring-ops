# EC2-based k3s (QA / preprod pattern). NOT APPLIED. Copy to aws-qa / aws-preprod
# and set a remote backend before first use.
terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
  # backend "s3" {
  #   bucket       = "CHANGE-ME-tfstate"
  #   key          = "k3s/aws-dev.tfstate"
  #   region       = "ap-south-1"
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region
}

module "cluster" {
  source = "../../modules/aws-ec2"

  env_name       = var.env_name
  agent_count    = var.agent_count
  admin_cidrs    = var.admin_cidrs
  ssh_public_key = file(pathexpand(var.ssh_public_key_path))
  tags           = { Project = "havcon" }
}

resource "local_file" "inventory" {
  filename        = "${path.module}/../../../ansible/inventories/${var.env_name}.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/../../templates/inventory.ini.tftpl", {
    env_name     = var.env_name
    target       = "aws-ec2"
    server       = module.cluster.server
    agents       = module.cluster.agents
    ansible_user = "ubuntu"
    ssh_key      = pathexpand(var.ssh_private_key_path)
    # kubectl reaches the API through an SSH tunnel via the bastion; see README.
    api_endpoint = "127.0.0.1"
    bastion      = module.cluster.bastion_ip
    admin_cidrs  = [module.cluster.vpc_cidr]
    node_cidrs   = [module.cluster.vpc_cidr]
  })
}
