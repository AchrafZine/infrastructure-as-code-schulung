output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.k3s_node.id
}

output "public_ip" {
  description = "Public IP of the k3s node"
  value       = aws_eip.k3s_eip.public_ip
}

output "ssh_command" {
  description = "SSH command to connect to the k3s node"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.k3s_eip.public_ip}"
}

output "app_url" {
  description = "URL to access the fullstack app (NodePort 30080)"
  value       = "http://${aws_eip.k3s_eip.public_ip}:30080"
}

output "private_key_path" {
  description = "Path to the auto-generated private key"
  value       = local_file.private_key.filename
}