output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.hardened_instance.id
}

output "public_ip" {
  description = "Public IP address of the EC2 instance (stable Elastic IP)"
  value       = aws_eip.hardened_eip.public_ip
}

output "public_dns" {
  description = "Public DNS name of the EC2 instance"
  value       = aws_eip.hardened_eip.public_dns
}

output "security_group_id" {
  description = "ID of the security group"
  value       = aws_security_group.hardened_sg.id
}

output "ssh_command" {
  description = "SSH command to connect to the hardened instance (port 2222)"
  value       = "ssh -p 2222 -i ${local_file.private_key.filename} ec2-user@${aws_eip.hardened_eip.public_ip}"
}

output "website_url" {
  description = "URL to access the hardened web server"
  value       = "http://${aws_eip.hardened_eip.public_ip}"
}

output "private_key_path" {
  description = "Path to the auto-generated private key file"
  value       = local_file.private_key.filename
}