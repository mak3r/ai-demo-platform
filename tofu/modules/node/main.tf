# One EC2 node from a SLES AMI, bootstrapped by cloud-init user-data.
resource "aws_instance" "this" {
  ami                                  = var.ami_id
  instance_type                        = var.instance_type
  subnet_id                            = var.subnet_id
  vpc_security_group_ids               = [var.security_group_id]
  key_name                             = var.key_name
  user_data                            = var.user_data
  user_data_replace_on_change          = false
  instance_initiated_shutdown_behavior = "stop" # TTL poweroff stops, keeps state valid

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1          # pods cannot read user-data (holds SCC code + join token)
  }

  root_block_device {
    volume_size           = var.root_volume_gb
    volume_type           = "gp3"
    throughput            = 250
    iops                  = 4000
    delete_on_termination = true
    tags                  = merge(var.tags, { Name = var.name })
  }

  tags = merge(var.tags, { Name = var.name })

  lifecycle {
    ignore_changes = [ami, user_data, tags["ExpiresAt"]]
  }
}
