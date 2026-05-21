locals {
  key_file = local_sensitive_file.vpn_private_key.filename
  fip      = openstack_networking_floatingip_v2.server_fip.address
}

output "server_floating_ip" {
  description = "Public floating IP of Instance 1 (VPN server)"
  value       = local.fip
}

output "key_file" {
  description = "Path to the auto-generated SSH private key"
  value       = local.key_file
}

# ── Tests that should WORK ────────────────────────────────────

output "test1_ssh_instance1" {
  description = "✅ Test 1: SSH directly to Instance 1 from your machine (should work)"
  value       = "ssh -i ${local.key_file} ubuntu@${local.fip}"
}

output "test2_http_instance1" {
  description = "✅ Test 2: HTTP to Instance 1 public web server (should work)"
  value       = "curl http://${local.fip}"
}

output "test3_ping_instance1" {
  description = "✅ Test 3: Ping Instance 1 from your machine (should work)"
  value       = "ping -c 4 ${local.fip}"
}

output "test4_ssh_instance2_via_vpn" {
  description = "✅ Test 4: SSH from Instance 1 to Instance 2 via VPN — run this from INSIDE Instance 1"
  value       = "ssh ubuntu@10.10.0.2"
}

output "test5_http_instance2_via_vpn" {
  description = "✅ Test 5: HTTP to Instance 2 private server — run this from INSIDE Instance 1"
  value       = "curl http://10.10.0.2"
}

output "test6_ping_instance2_via_vpn" {
  description = "✅ Test 6: Ping Instance 2 via VPN — run this from INSIDE Instance 1"
  value       = "ping -c 4 10.10.0.2"
}

# ── Jump-host shortcuts (run from your machine) ───────────────

output "jump_ssh_instance2" {
  description = "SSH to Instance 2 via jump host (from your machine, after VPN is up)"
  value       = "ssh -i ${local.key_file} -J ubuntu@${local.fip} ubuntu@10.10.0.2"
}

output "jump_vpn_result" {
  description = "Read VPN self-test results from Instance 2 via jump host"
  value       = "ssh -i ${local.key_file} -J ubuntu@${local.fip} ubuntu@10.10.0.2 'cat /home/ubuntu/vpn_test.txt'"
}

# ── Log and diagnostics ───────────────────────────────────────

output "check_server_log" {
  description = "Read the server (Instance 1) cloud-init setup log"
  value       = "ssh -i ${local.key_file} ubuntu@${local.fip} 'sudo cat /var/log/userdata.log'"
}

output "check_client_log" {
  description = "Read the client (Instance 2) cloud-init setup log via jump host"
  value       = "ssh -i ${local.key_file} -J ubuntu@${local.fip} ubuntu@10.10.0.2 'sudo cat /var/log/userdata.log'"
}

output "wg_status_server" {
  description = "Check WireGuard peer status on Instance 1"
  value       = "ssh -i ${local.key_file} ubuntu@${local.fip} 'sudo wg show'"
}

# ── Destroy reminder ─────────────────────────────────────────

output "destroy_command" {
  description = "Clean up all resources"
  value       = "tofu destroy -auto-approve && rm -f ${local.key_file}"
}
