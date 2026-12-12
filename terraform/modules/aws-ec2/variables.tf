variable "env_name" {
  type = string
}

variable "agent_count" {
  type    = number
  default = 2
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "admin_cidrs" {
  description = "CIDRs allowed to SSH to the bastion (e.g. office / VPN egress)."
  type        = list(string)
}

variable "arch" {
  description = "amd64 or arm64; must match the instance types."
  type        = string
  default     = "arm64"
}

variable "bastion_instance_type" {
  type    = string
  default = "t4g.nano"
}

variable "server_instance_type" {
  type    = string
  default = "t4g.medium"
}

variable "agent_instance_type" {
  type    = string
  default = "t4g.medium"
}

variable "disk_gb" {
  type    = number
  default = 30
}

variable "ssh_public_key" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
