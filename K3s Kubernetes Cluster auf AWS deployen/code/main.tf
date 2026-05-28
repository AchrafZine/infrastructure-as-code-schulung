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
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ---------------------------------------------------------------------------
# SSH key pair — auto-generated, no manual creation required
# ---------------------------------------------------------------------------

resource "tls_private_key" "k3s_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "k3s_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.k3s_key.public_key_openssh

  tags = {
    Name      = "${var.instance_name}-key"
    ManagedBy = "OpenTofu"
  }
}

# Save the private key locally for SSH access
resource "local_file" "private_key" {
  content         = tls_private_key.k3s_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0400"
}

# ---------------------------------------------------------------------------
# AMI — latest Ubuntu 22.04 LTS, resolved automatically per region
# ---------------------------------------------------------------------------

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ---------------------------------------------------------------------------
# Security group — open ports required for K3s and future workloads
# ---------------------------------------------------------------------------

resource "aws_security_group" "k3s_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for K3s single-node cluster"

  # SSH — required for provisioners and manual access
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  # Kubernetes API server — kubectl connects on this port
  ingress {
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Kubernetes API server"
  }

  # HTTP — for future Ingress or NodePort services
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP"
  }

  # HTTPS — for future TLS Ingress
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS"
  }

  # All outbound — needed for K3s install, container image pulls, etc.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "All outbound traffic"
  }

  tags = {
    Name        = "${var.instance_name}-sg"
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# EC2 instance — K3s is installed automatically via user_data on first boot
# ---------------------------------------------------------------------------

resource "aws_instance" "k3s_node" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.k3s_keypair.key_name
  vpc_security_group_ids = [aws_security_group.k3s_sg.id]

  user_data = <<-EOF
    #!/bin/bash
    set -e
    exec > /var/log/user-data.log 2>&1

    echo "=== Starting K3s installation at $(date) ==="

    apt-get update -y
    apt-get install -y curl

    # Install K3s in single-node server mode
    # --write-kubeconfig-mode 644 makes the kubeconfig readable without sudo
    curl -sfL https://get.k3s.io | sh -s - \
      --write-kubeconfig-mode 644

    # Wait until the node reports Ready before exiting
    echo "=== Waiting for K3s node to be Ready ==="
    until kubectl get nodes | grep -q " Ready"; do
      echo "Node not ready yet, retrying in 10s..."
      sleep 10
    done

    echo "=== K3s node is Ready at $(date) ==="
    kubectl get nodes
  EOF

  tags = {
    Name        = var.instance_name
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Elastic IP — stable public address that survives instance reboots
# ---------------------------------------------------------------------------

resource "aws_eip" "k3s_eip" {
  instance = aws_instance.k3s_node.id
  domain   = "vpc"

  tags = {
    Name        = "${var.instance_name}-eip"
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Kubeconfig retrieval — fetched from the instance and saved to ~/.kube/config
# ---------------------------------------------------------------------------

resource "null_resource" "get_kubeconfig" {
  depends_on = [aws_eip.k3s_eip]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.k3s_key.private_key_pem
    host        = aws_eip.k3s_eip.public_ip
    timeout     = "5m"
  }

  # Wait on the remote instance until K3s is fully operational
  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for K3s to be fully up...'",
      "until sudo k3s kubectl get nodes | grep -q ' Ready'; do sleep 10; done",
      "echo 'K3s is ready!'",
    ]
  }

  # Pull the kubeconfig locally, replace 127.0.0.1 with the public IP
  # so kubectl can reach the API server from the local machine
  provisioner "local-exec" {
    command = <<-CMD
      mkdir -p ~/.kube
      ssh -o StrictHostKeyChecking=no \
          -i ${local_file.private_key.filename} \
          ubuntu@${aws_eip.k3s_eip.public_ip} \
          "sudo cat /etc/rancher/k3s/k3s.yaml" \
      | sed 's/127.0.0.1/${aws_eip.k3s_eip.public_ip}/g' \
      > ~/.kube/config
      chmod 600 ~/.kube/config
      echo "Kubeconfig saved to ~/.kube/config"
    CMD
  }

  # Re-run whenever the instance or the EIP changes
  triggers = {
    instance_id = aws_instance.k3s_node.id
    eip_id      = aws_eip.k3s_eip.id
  }
}
