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

# ─── SSH KEY PAIR ──────────────────────────────────────────────
resource "tls_private_key" "k3s_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "k3s_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.k3s_key.public_key_openssh
  tags       = { Name = "${var.instance_name}-key", ManagedBy = "OpenTofu" }
}

resource "local_file" "private_key" {
  content         = tls_private_key.k3s_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0400"
}

# ─── AMI — latest Ubuntu 22.04 LTS ─────────────────────────────
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ─── SECURITY GROUP ────────────────────────────────────────────
resource "aws_security_group" "k3s_sg" {
  name        = "${var.instance_name}-sg"
  description = "k3s cluster: SSH (22), HTTP (80), HTTPS (443), k3s API (6443)"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "K8s API"
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.instance_name}-sg", ManagedBy = "OpenTofu" }
}

# ─── EC2 INSTANCE + k3s installation via user_data ─────────────
resource "aws_instance" "k3s_node" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.k3s_keypair.key_name
  vpc_security_group_ids = [aws_security_group.k3s_sg.id]

  user_data = <<EOF
#!/bin/bash
exec > /var/log/k3s-install.log 2>&1
set -e

echo "=== k3s install started at $(date) ==="
echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Install k3s (single-node cluster, no traefik to keep it minimal)
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable traefik --write-kubeconfig-mode 644" sh -

# Wait for k3s to be ready
until kubectl get nodes 2>/dev/null | grep -q Ready; do
  echo "Waiting for k3s node to be Ready..."
  sleep 5
done

# Create a test namespace + deployment to verify cluster works
kubectl create namespace test 2>/dev/null || true
kubectl create deployment nginx-test --image=nginx:alpine -n test 2>/dev/null || true
kubectl expose deployment nginx-test --port=80 -n test 2>/dev/null || true

echo "=== k3s installed and ready at $(date) ==="
EOF

  tags = { Name = var.instance_name, ManagedBy = "OpenTofu" }
}

# ─── ELASTIC IP ─────────────────────────────────────────────────
resource "aws_eip" "k3s_eip" {
  instance = aws_instance.k3s_node.id
  domain   = "vpc"
  tags     = { Name = "${var.instance_name}-eip", ManagedBy = "OpenTofu" }
}