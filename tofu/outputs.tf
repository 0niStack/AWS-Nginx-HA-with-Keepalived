output "vip_private_ip" {
  value = local.vip_private_ip
}

output "vip_public_ip" {
  description = "Empty when expose_public = false"
  value       = var.expose_public ? aws_eip.vip[0].public_ip : ""
}

output "proxy_public_ips" {
  value = aws_eip.proxy_mgmt[*].public_ip
}

output "proxy_private_ips" {
  value = local.proxy_ips
}

output "backend_public_ips" {
  value = aws_instance.backend[*].public_ip
}

output "backend_private_ips" {
  value = local.backend_ips
}

output "ssh_private_key_path" {
  value = pathexpand(var.ssh_private_key_path)
}
