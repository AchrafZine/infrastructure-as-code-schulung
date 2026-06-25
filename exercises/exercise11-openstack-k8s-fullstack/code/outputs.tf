output "floating_ip" {
  description = "Floating IP of the k3s node (internal, reachable from DevStack host)"
  value       = openstack_networking_floatingip_v2.k3s_fip.address
}

output "ssh_command" {
  description = "SSH command to connect to the k3s node"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.k3s_fip.address}"
}

output "app_url" {
  description = "URL via floating IP (works only from DevStack host — use curl for testing)"
  value       = "http://${openstack_networking_floatingip_v2.k3s_fip.address}:30080"
}

output "app_url_host" {
  description = "URL via DevStack host IP (reachable from any machine on the network)"
  value       = "http://172.17.7.10:30080"
}

output "private_key_path" {
  description = "Path to the auto-generated private key"
  value       = local_sensitive_file.private_key.filename
}