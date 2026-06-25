output "instance_id" {
  description = "UUID of the OpenStack compute instance"
  value       = openstack_compute_instance_v2.fullstack_app.id
}

output "floating_ip" {
  description = "Floating IP address of the instance (reachable directly from this DevStack host)"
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
  description = "URL to access the Angular frontend (via the floating IP, directly from this host)"
  value       = "http://${openstack_networking_floatingip_v2.fullstack_fip.address}:8080"
}

output "check_setup_logs" {
  description = "SSH command to read the first-boot Docker installation log"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.fullstack_fip.address} 'sudo cat /var/log/userdata.log'"
}

output "check_containers" {
  description = "SSH command to check the status of the running Docker containers"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.fullstack_fip.address} 'cd ~/app && sudo docker compose ps'"
}
