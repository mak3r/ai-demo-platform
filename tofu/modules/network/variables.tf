variable "name" {
  type = string
}

variable "vpc_cidr" {
  # Must NOT overlap RKE2/k3s defaults: pods 10.42.0.0/16, services 10.43.0.0/16.
  # (With 10.42/16 the VPC DNS resolver at .0.2 collides with the CoreDNS pod IP.)
  type    = string
  default = "10.100.0.0/16"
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
