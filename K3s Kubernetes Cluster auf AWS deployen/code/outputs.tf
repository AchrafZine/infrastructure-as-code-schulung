output "instance_id" {
  description = "ID of the EC2 instance running K3s"
  value       = aws_instance.k3s_node.id
}

output "public_ip" {
  description = "Elastic (static) public IP address of the K3s node"
  value       = aws_eip.k3s_eip.public_ip
}

output "public_dns" {
  description = "Public DNS hostname of the K3s node"
  value       = aws_eip.k3s_eip.public_dns
}

output "security_group_id" {
  description = "ID of the security group attached to the K3s node"
  value       = aws_security_group.k3s_sg.id
}

output "ami_used" {
  description = "AMI ID automatically selected (latest Ubuntu 22.04 LTS)"
  value       = data.aws_ami.ubuntu.id
}

output "private_key_path" {
  description = "Path to the auto-generated private key file saved on this machine"
  value       = local_file.private_key.filename
}

output "ssh_command" {
  description = "SSH command to connect to the K3s node"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k3s_eip.public_ip}"
}

output "check_install_logs" {
  description = "SSH command to read the first-boot K3s installation log"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k3s_eip.public_ip} 'sudo cat /var/log/user-data.log'"
}

output "check_nodes" {
  description = "Command to verify the K3s node is Ready"
  value       = "kubectl get nodes"
}

output "kubeconfig_path" {
  description = "Path where the kubeconfig was saved locally"
  value       = "~/.kube/config"
}
