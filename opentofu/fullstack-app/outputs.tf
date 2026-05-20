output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.fullstack_app.id
}

output "public_ip" {
  description = "Elastic (static) public IP address of the instance"
  value       = aws_eip.fullstack_eip.public_ip
}

output "public_dns" {
  description = "Public DNS hostname of the instance"
  value       = aws_eip.fullstack_eip.public_dns
}

output "security_group_id" {
  description = "ID of the security group"
  value       = aws_security_group.fullstack_sg.id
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
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.fullstack_eip.public_ip}"
}

output "app_url" {
  description = "URL to access the Angular frontend application"
  value       = "http://${aws_eip.fullstack_eip.public_ip}:8080"
}

output "check_setup_logs" {
  description = "SSH command to read the first-boot Docker installation log"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.fullstack_eip.public_ip} 'sudo cat /var/log/user-data.log'"
}

output "check_containers" {
  description = "SSH command to check the status of the running Docker containers"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_eip.fullstack_eip.public_ip} 'cd ~/app && sudo docker compose ps'"
}
