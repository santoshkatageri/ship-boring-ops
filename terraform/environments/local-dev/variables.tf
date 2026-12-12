variable "env_name" {
  type    = string
  default = "havcon-dev"
}

variable "worker_count" {
  type    = number
  default = 1
}

variable "node_image" {
  type    = string
  default = null
}
