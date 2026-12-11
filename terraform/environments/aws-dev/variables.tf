variable "env_name" {
  type    = string
  default = "havcon-aws-dev"
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "agent_count" {
  type    = number
  default = 2
}

variable "admin_cidrs" {
  description = "Your public IP/VPN CIDRs allowed to SSH to the bastion."
  type        = list(string)
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "ssh_private_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519"
}
