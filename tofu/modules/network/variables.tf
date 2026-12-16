variable "name" {
  type = string
}

variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
}

variable "availability_zone" {
  type    = string
  default = null
}

variable "admin_cidr" {
  description = "CIDR allowed to reach SSH, the Kubernetes API and NodePorts (your IP /32)"
  type        = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
