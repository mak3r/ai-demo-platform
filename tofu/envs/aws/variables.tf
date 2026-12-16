variable "aws_region" {
  type = string
}

variable "aws_profile" {
  type = string
}

variable "cluster_name" {
  type    = string
  default = "aidemo"
}

variable "demo" {
  description = "Which demo created the cluster (tag only)"
  type        = string
  default     = "platform"
}

variable "admin_cidr" {
  description = "Your public IP as /32; the Makefile detects it"
  type        = string
}

variable "ssh_public_key" {
  type = string
}

variable "ami_id" {
  description = "SLES BYOS AMI; resolved by scripts/resolve-ami.sh"
  type        = string
}

variable "availability_zone" {
  description = "AZ for the subnet; empty = first AZ in the region"
  type        = string
  default     = ""
}

variable "gpu_instance_type" {
  type    = string
  default = "g6.xlarge"
}

variable "server_instance_type" {
  description = "Empty = same as gpu_instance_type (server also runs GPU workloads)"
  type        = string
  default     = ""
}

variable "gpu_agent_count" {
  type    = number
  default = 0
}

variable "root_volume_gb" {
  type    = number
  default = 200
}

variable "scc_regcode" {
  type      = string
  sensitive = true
}

variable "scc_email" {
  type    = string
  default = ""
}

variable "rke2_channel" {
  type    = string
  default = "stable"
}

variable "gpu_driver_mode" {
  description = "operator (driver container) or host (zypper-installed driver)"
  type        = string
  default     = "operator"
  validation {
    condition     = contains(["operator", "host"], var.gpu_driver_mode)
    error_message = "gpu_driver_mode must be operator or host."
  }
}

variable "expires_at" {
  description = "UTC timestamp (YYYY-MM-DDTHH:MM:SSZ) when nodes power off"
  type        = string
}

variable "budget_usd" {
  type    = number
  default = 100
}

variable "budget_email" {
  type    = string
  default = ""
}
