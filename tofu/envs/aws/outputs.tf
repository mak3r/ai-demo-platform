output "server_public_ip" {
  value = aws_eip.server.public_ip
}

output "server_private_ip" {
  value = module.server.private_ip
}

output "instance_ids" {
  value = join(" ", concat([module.server.id], module.gpu_agent[*].id))
}

output "agent_public_ips" {
  value = join(" ", module.gpu_agent[*].public_ip)
}

output "ssh_user" {
  value = "ec2-user"
}
