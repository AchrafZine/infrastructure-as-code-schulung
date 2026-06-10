output "instance_id" {
  description = "UUID of the OpenStack compute instance"
  value       = openstack_compute_instance_v2.k8s.id
}

output "floating_ip" {
  description = "Floating IP (reachable from the DevStack host only, not from other machines)"
  value       = openstack_networking_floatingip_v2.k8s_fip.address
}

output "security_group_id" {
  description = "UUID of the security group"
  value       = openstack_networking_secgroup_v2.k8s_sg.id
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_sensitive_file.private_key.filename
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.k8s_fip.address}"
}

output "kubeconfig_path" {
  description = "Path to the kubeconfig file (server = floating IP). Also written to ~/.kube/config — used directly on the DevStack host."
  value       = "${path.module}/${var.instance_name}-kubeconfig.yaml"
}

output "kubeconfig_remote_path" {
  description = <<-EOT
    Path to the kubeconfig file (server = DevStack host IP).
    Use this KUBECONFIG from any machine on the university network — it relies
    on the DNAT rule set up by local-exec to reach the cluster's floating IP.
  EOT
  value = "${path.module}/${var.instance_name}-kubeconfig-remote.yaml"
}

output "k8s_api_url" {
  description = <<-EOT
    Kubernetes API server URL via the floating IP.
    Reachable directly from the DevStack host (used in the default kubeconfig).
  EOT
  value = "https://${openstack_networking_floatingip_v2.k8s_fip.address}:6443"
}

output "k8s_api_url_remote" {
  description = <<-EOT
    Kubernetes API server URL via the DevStack host IP.
    Reachable from any machine on the university network thanks to the DNAT
    rule set up by local-exec. Use with kubeconfig_remote_path.
  EOT
  value = "https://${var.devstack_host_ip}:6443"
}

output "kubectl_get_nodes" {
  description = "kubectl command to verify the cluster node status"
  value       = "kubectl get nodes"
}

output "kubectl_get_all" {
  description = "kubectl command to list all resources in all namespaces"
  value       = "kubectl get all -A"
}

output "check_k3s_logs" {
  description = "SSH command to stream the K3s service logs on the instance"
  value       = "ssh -i ${local_sensitive_file.private_key.filename} ubuntu@${openstack_networking_floatingip_v2.k8s_fip.address} 'sudo journalctl -u k3s -f'"
}
