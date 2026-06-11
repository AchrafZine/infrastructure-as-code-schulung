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
# SSH key pair — Auto-generated if key_name is not provided.
# ---------------------------------------------------------------------------

#resource "tls_private_key" "k3s_key" {
 # count     = var.key_name == null ? 1 : 0
 # algorithm = "RSA"
 # rsa_bits  = 4096
#}

#resource "aws_key_pair" "k3s_keypair" {
 # count      = var.key_name == null ? 1 : 0
 # key_name   = "${var.instance_name}-key"
  #public_key = tls_private_key.k3s_key[0].public_key_openssh

  #tags = {
   # Name      = "${var.instance_name}-key"
   # ManagedBy = "OpenTofu"
 # }
#}

#resource "local_file" "private_key" {
 # count           = var.key_name == null ? 1 : 0
 # content         = tls_private_key.k3s_key[0].private_key_pem
  #filename        = "${path.module}/${var.instance_name}-key.pem"
  #file_permission = "0400"
#}

# ---------------------------------------------------------------------------
# Locals — Resolves key, security group, and private key based on the environment
# ---------------------------------------------------------------------------

locals {
  key_name          = var.key_name != null ? var.key_name : aws_key_pair.k3s_keypair[0].key_name
  security_group_id = var.security_group_id != null ? var.security_group_id : aws_security_group.k3s_sg[0].id
  private_key_pem   = var.key_name != null ? file(var.private_key_path) : tls_private_key.k3s_key[0].private_key_pem
  private_key_path  = var.key_name != null ? var.private_key_path : local_file.private_key[0].filename
}

# ---------------------------------------------------------------------------
# AMI — auto
# ---------------------------------------------------------------------------

#data "aws_ami" "ubuntu" {
 # count       = var.ami_id == "" ? 1 : 0
#  most_recent = true
#  owners      = ["099720109477"]
#
#  filter {
    name   = "name"
#    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
 # }
#
 # filter {
 #   name   = "virtualization-type"
 #   values = ["hvm"]
 # }
#}

#locals {
 # ami_id = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu[0].id
#}

# ---------------------------------------------------------------------------
# Security Group — Only created if security_group_id is not provided.
# ---------------------------------------------------------------------------

resource "aws_security_group" "k3s_sg" {
  count       = var.security_group_id == null ? 1 : 0
  name        = "${var.instance_name}-sg"
  description = "Security group for K3s single-node cluster"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  ingress {
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Kubernetes API server"
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP"
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS"
  }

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
# EC2 Instance — K3s with public IP in the SSL certificate
# ---------------------------------------------------------------------------

resource "aws_instance" "k3s_node" {
  ami                    = "ami-005e66ba9068f1c2a"
  instance_type          = var.instance_type
  key_name               = "vockey"
  vpc_security_group_ids =[sg-02e27b6e25a9c09cc]

  user_data = <<-USERDATA
    #!/bin/bash
    exec > /var/log/user-data.log 2>&1

    echo "=== Starting K3s installation at $(date) ==="

    apt-get update -y
    apt-get install -y curl

    # Récupérer l'IP publique pour l'inclure dans le certificat SSL
    PUBLIC_IP=$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4)
    echo "=== Public IP: $PUBLIC_IP ==="

    # Configurer K3s avec l'IP publique dans le certificat
    mkdir -p /etc/rancher/k3s
    cat > /etc/rancher/k3s/config.yaml << EOF
tls-san:
  - $PUBLIC_IP
  - 127.0.0.1
write-kubeconfig-mode: "644"
EOF

    # Installer K3s
    curl -sfL https://get.k3s.io | sh -

    echo "=== Waiting for K3s node to be Ready ==="
    until /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q " Ready"; do
      echo "Node not ready yet, retrying in 10s..."
      sleep 10
    done

    echo "=== K3s node is Ready at $(date) ==="
    /usr/local/bin/kubectl get nodes
  USERDATA

  tags = {
    Name        = var.instance_name
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Elastic IP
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
# Kubeconfig — Automatically retrieved from ~/.kube/config
# ---------------------------------------------------------------------------

#resource "null_resource" "get_kubeconfig" {
 # depends_on = [aws_eip.k3s_eip]

  #connection {
   # type        = "ssh"
    #user        = "ubuntu"
    #private_key = local.private_key_pem
    #host        = aws_eip.k3s_eip.public_ip
    #timeout     = "8m"
  #}

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for K3s to be fully up...'",
      "until sudo k3s kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 10; done",
      "echo 'K3s is ready!'",
    ]
  }

  provisioner "local-exec" {
    command = "mkdir -p ~/.kube && ssh -o StrictHostKeyChecking=no -i ${local.private_key_path} ubuntu@${aws_eip.k3s_eip.public_ip} 'sudo cat /etc/rancher/k3s/k3s.yaml' | sed 's/127.0.0.1/${aws_eip.k3s_eip.public_ip}/g' > ~/.kube/config && chmod 600 ~/.kube/config && echo 'Kubeconfig saved to ~/.kube/config'"
  }

  triggers = {
    instance_id = aws_instance.k3s_node.id
    eip_id      = aws_eip.k3s_eip.id
  }
}
