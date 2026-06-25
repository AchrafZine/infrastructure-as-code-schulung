output "server_ip" {
  description = "Public IP of Instance 1 (VPN server)"
  value       = aws_eip.vpn_server_ip.public_ip
}

output "server_http" {
  description = "Test 1: Instance 1 public web server (should work from your machine)"
  value       = "curl http://${aws_eip.vpn_server_ip.public_ip}"
}

output "ssh_instance1" {
  description = "Test 2: SSH directly to Instance 1 from your machine (should work)"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.vpn_server_ip.public_ip}"
}

output "ssh_instance2_from_instance1" {
  description = "Test 3: Run this from INSIDE Instance 1 to SSH to Instance 2 via VPN"
  value       = "ssh ubuntu@10.10.0.2"
}

output "http_instance2_from_instance1" {
  description = "Test 4: Run this from INSIDE Instance 1 to reach Instance 2 private web server"
  value       = "curl http://10.10.0.2"
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_file.private_key.filename
}

output "check_server_log" {
  description = "Read the server (Instance 1) setup log"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.vpn_server_ip.public_ip} 'sudo cat /var/log/userdata.log'"
}

output "check_client_log" {
  description = "Read the client (Instance 2) setup log via jump host"
  value       = "ssh -i ${local_file.private_key.filename} -J ubuntu@${aws_eip.vpn_server_ip.public_ip} ubuntu@10.10.0.2 'sudo cat /var/log/userdata.log'"
}

output "check_vpn_result" {
  description = "Read VPN test results from Instance 2 via jump host"
  value       = "ssh -i ${local_file.private_key.filename} -J ubuntu@${aws_eip.vpn_server_ip.public_ip} ubuntu@10.10.0.2 'cat /home/ubuntu/vpn_test.txt'"
}

output "wg_status_server" {
  description = "Check WireGuard status on Instance 1"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.vpn_server_ip.public_ip} 'sudo wg show'"
}