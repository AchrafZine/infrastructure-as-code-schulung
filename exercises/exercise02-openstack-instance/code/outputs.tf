output "floating_ip" {
  description = "Floating IP (internal, only reachable from DevStack host)"
  value       = openstack_networking_floatingip_v2.web_fip.address
}

output "website_url" {
  description = "URL to access the web server from any browser"
  value       = "http://${var.host_ip}:8081"
}

output "ssh_command" {
  description = "SSH into the instance"
  value       = "ssh -i ./basic-web-key.pem ubuntu@${openstack_networking_floatingip_v2.web_fip.address}"
}