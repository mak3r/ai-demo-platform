locals {
  name = var.cluster_name
  tags = {
    Project   = "ai-demo"
    Cluster   = var.cluster_name
    Demo      = var.demo
    ExpiresAt = var.expires_at
    ManagedBy = "opentofu"
  }
  server_type = coalesce(var.server_instance_type, var.gpu_instance_type)
  server_gpu  = var.server_instance_type == "" || var.server_instance_type == var.gpu_instance_type

  bootstrap_common = {
    rke2_token      = random_password.rke2_token.result
    rke2_channel    = var.rke2_channel
    scc_regcode     = var.scc_regcode
    scc_email       = var.scc_email
    gpu_driver_mode = var.gpu_driver_mode
    expires_at      = var.expires_at
    cluster_name    = var.cluster_name
  }
}

resource "random_password" "rke2_token" {
  length  = 48
  special = false
}

resource "aws_key_pair" "demo" {
  key_name   = "${local.name}-key"
  public_key = var.ssh_public_key
}

module "network" {
  source            = "../../modules/network"
  name              = local.name
  admin_cidr        = var.admin_cidr
  availability_zone = var.availability_zone == "" ? null : var.availability_zone
}

# Stable public IP so the kubeconfig and TLS SAN survive stop/start (TTL).
resource "aws_eip" "server" {
  domain = "vpc"
  tags   = { Name = "${local.name}-server" }
}

module "server" {
  source            = "../../modules/node"
  name              = "${local.name}-server"
  ami_id            = var.ami_id
  instance_type     = local.server_type
  subnet_id         = module.network.subnet_id
  security_group_id = module.network.security_group_id
  key_name          = aws_key_pair.demo.key_name
  root_volume_gb    = var.root_volume_gb
  tags              = { Role = "server", GPU = tostring(local.server_gpu) }
  user_data = templatefile("${path.module}/../../../bootstrap/sles-node.sh.tftpl", merge(local.bootstrap_common, {
    role       = "server"
    server_url = ""
    tls_san    = aws_eip.server.public_ip
    has_gpu    = local.server_gpu
  }))
}

resource "aws_eip_association" "server" {
  instance_id   = module.server.id
  allocation_id = aws_eip.server.id
}

module "gpu_agent" {
  source            = "../../modules/node"
  count             = var.gpu_agent_count
  name              = "${local.name}-gpu-${count.index}"
  ami_id            = var.ami_id
  instance_type     = var.gpu_instance_type
  subnet_id         = module.network.subnet_id
  security_group_id = module.network.security_group_id
  key_name          = aws_key_pair.demo.key_name
  root_volume_gb    = var.root_volume_gb
  tags              = { Role = "agent", GPU = "true" }
  user_data = templatefile("${path.module}/../../../bootstrap/sles-node.sh.tftpl", merge(local.bootstrap_common, {
    role       = "agent"
    server_url = "https://${module.server.private_ip}:9345"
    tls_san    = ""
    has_gpu    = true
  }))
}

resource "aws_budgets_budget" "demo" {
  count        = var.budget_email == "" ? 0 : 1
  name         = "${local.name}-ai-demo"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }
}
