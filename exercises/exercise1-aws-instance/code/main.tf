terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ---------------------------------------------------------------------------
# SSH key pair — generated automatically, no manual creation required
# ---------------------------------------------------------------------------

# Generate an RSA 4096-bit private key in memory
resource "tls_private_key" "web_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the public key in AWS so EC2 can inject it into the instance
resource "aws_key_pair" "web_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.web_key.public_key_openssh

  tags = {
    Name      = "${var.instance_name}-key"
    ManagedBy = "OpenTofu"
  }
}

# Save the private key locally so you can SSH into the instance
resource "local_file" "private_key" {
  content         = tls_private_key.web_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0400" # owner read-only (required by SSH)
}

# Security Group allowing SSH and HTTP
resource "aws_security_group" "web_sg" {
  name        = "web-server-sg"
  description = "Security group for web server"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP access"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "web-server-sg"
  }
}

# EC2 Instance with Ubuntu 22.04
resource "aws_instance" "web_server" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.web_keypair.key_name
  vpc_security_group_ids = [aws_security_group.web_sg.id]

  user_data = <<-EOF
  #!/bin/bash
  apt update -y
  apt install -y apache2
  systemctl start apache2
  systemctl enable apache2
  echo "<h1>Hello from Ubuntu EC2 Instance - ${var.instance_name}</h1>" > /var/www/html/index.html
  echo "<p>Instance ID: $(curl -s http://169.254.169.254/latest/meta-data/instance-id)</p>" >> /var/www/html/index.html
  echo "<p>Availability Zone: $(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone)</p>" >> /var/www/html/index.html
EOF

  tags = {
    Name        = var.instance_name
    Environment = "test"
    ManagedBy   = "OpenTofu"
  }
}

# Elastic IP for consistent access
resource "aws_eip" "web_eip" {
  instance = aws_instance.web_server.id
  domain   = "vpc"

  tags = {
    Name = "${var.instance_name}-eip"
  }
}