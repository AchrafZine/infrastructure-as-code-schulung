output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.k3s_node.id
}

output "public_ip" {
  description = "Public IP address of the k3s node (Elastic IP)"
  value       = aws_eip.k3s_eip.public_ip
}

output "ssh_command" {
  description = "SSH command to connect to the k3s node"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k3s_eip.public_ip}"
}

output "kubeconfig_command" {
  description = "Command to fetch kubeconfig from the node"
  value       = "scp -i ${local_file.private_key.filename} ubuntu@${aws_eip.k3s_eip.public_ip}:/etc/rancher/k3s/k3s.yaml ./k3s.yaml && sed -i 's/127.0.0.1/${aws_eip.k3s_eip.public_ip}/' ./k3s.yaml && export KUBECONFIG=./k3s.yaml && kubectl get nodes"
}

output "private_key_path" {
  description = "Path to the auto-generated private key file"
  value       = local_file.private_key.filename
}