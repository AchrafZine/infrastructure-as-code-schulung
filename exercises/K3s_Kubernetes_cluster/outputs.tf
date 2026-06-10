output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.k3s_node.id
}

output "public_ip" {
  description = "Elastic public IP of the K3s node"
  value       = aws_eip.k3s_eip.public_ip
}

output "public_dns" {
  description = "Public DNS hostname of the instance"
  value       = aws_eip.k3s_eip.public_dns
}

output "ssh_command" {
  description = "SSH command to connect to the K3s node"
  value       = "ssh -i ~/.ssh/labsuser.pem ubuntu@${aws_eip.k3s_eip.public_ip}"
}

output "check_nodes" {
  description = "kubectl command to verify the cluster"
  value       = "kubectl get nodes"
}

output "check_install_logs" {
  description = "SSH command to read the K3s installation log"
  value       = "ssh -i ~/.ssh/labsuser.pem ubuntu@${aws_eip.k3s_eip.public_ip} 'sudo cat /var/log/user-data.log'"
}

output "kubeconfig_path" {
  description = "Path where kubeconfig is saved locally"
  value       = "~/.kube/config"
}