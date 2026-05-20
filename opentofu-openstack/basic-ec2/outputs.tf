output "floating_ip" {
  description = "Public floating IP of the web server"
  value       = openstack_networking_floatingip_v2.web_fip.address
}

output "website_url" {
  description = "URL to test the web server"
  value       = "http://${openstack_networking_floatingip_v2.web_fip.address}"
}

output "ssh_command" {
  description = "SSH into the instance"
  value       = "ssh -i ./basic-web-key.pem ubuntu@${openstack_networking_floatingip_v2.web_fip.address}"
}

output "check_log" {
  description = "Read the cloud-init setup log"
  value       = "ssh -i ./basic-web-key.pem ubuntu@${openstack_networking_floatingip_v2.web_fip.address} 'sudo cat /var/log/userdata.log'"
}

output "curl_test" {
  description = "Curl command to test HTTP"
  value       = "curl -s http://${openstack_networking_floatingip_v2.web_fip.address}"
}
