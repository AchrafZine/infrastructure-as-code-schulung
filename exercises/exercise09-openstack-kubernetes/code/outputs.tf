output "floating_ip" {
  description = "Floating IP of the k3s node (internal, reachable from DevStack host)"
  value       = openstack_networking_floatingip_v2.k3s_fip.address
}

output "ssh_command" {
  description = "SSH command to connect to the k3s node"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.k3s_fip.address}"
}

output "kubeconfig_command" {
  description = "Command to fetch kubeconfig from the node"
  value       = "scp -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.k3s_fip.address}:/etc/rancher/k3s/k3s.yaml ./k3s.yaml && sed -i 's/127.0.0.1/${openstack_networking_floatingip_v2.k3s_fip.address}/' ./k3s.yaml && export KUBECONFIG=./k3s.yaml && kubectl get nodes"
}

output "private_key_path" {
  description = "Path to the auto-generated private key file"
  value       = local_sensitive_file.private_key.filename
}