output "instance_id" {
  description = "UUID of the OpenStack compute instance"
  value       = openstack_compute_instance_v2.fullstack_app.id
}

output "floating_ip" {
  description = "Floating IP (reachable from the DevStack host only, not from your browser)"
  value       = openstack_networking_floatingip_v2.fullstack_fip.address
}

output "security_group_id" {
  description = "UUID of the security group"
  value       = openstack_networking_secgroup_v2.fullstack_sg.id
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_sensitive_file.private_key.filename
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.fullstack_fip.address}"
}

output "app_url" {
  description = <<-EOT
    URL to open in your browser.
    172.24.4.x is the OpenStack floating IP — only reachable from the DevStack
    host itself.  The DNAT rule set by local-exec forwards 172.17.7.10:8080 →
    floating_ip:8080, so use the DevStack host IP from any machine on the
    university network.
  EOT
  value = "http://${var.devstack_host_ip}:8080"
}

output "app_url_floating" {
  description = "Direct URL via floating IP (works only from the DevStack host — e.g. curl)"
  value       = "http://${openstack_networking_floatingip_v2.fullstack_fip.address}:8080"
}

output "check_containers" {
  description = "SSH command to check the status of the running Docker containers"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.fullstack_fip.address} 'sudo docker ps'"
}
