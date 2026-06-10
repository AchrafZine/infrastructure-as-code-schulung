output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.k8s.id
}

output "public_ip" {
  description = "Elastic (static) public IP address of the instance"
  value       = aws_eip.k8s_eip.public_ip
}

output "public_dns" {
  description = "Public DNS hostname of the instance"
  value       = aws_eip.k8s_eip.public_dns
}

output "security_group_id" {
  description = "ID of the security group"
  value       = aws_security_group.k8s_sg.id
}

output "ami_used" {
  description = "AMI ID that was automatically selected (latest Ubuntu 22.04 LTS)"
  value       = data.aws_ami.ubuntu.id
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_file.private_key.filename
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k8s_eip.public_ip}"
}

output "kubeconfig_path" {
  description = "Path to the kubeconfig file written locally by the kubeconfig provisioner"
  value       = "${path.module}/${var.instance_name}-kubeconfig.yaml"
}

output "k8s_api_url" {
  description = "Kubernetes API server URL — used by kubectl and in the kubeconfig"
  value       = "https://${aws_eip.k8s_eip.public_ip}:6443"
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
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k8s_eip.public_ip} 'sudo journalctl -u k3s -f'"
}

output "check_setup_logs" {
  description = "SSH command to read the first-boot K3s installation log"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k8s_eip.public_ip} 'sudo cat /var/log/user-data.log'"
}
