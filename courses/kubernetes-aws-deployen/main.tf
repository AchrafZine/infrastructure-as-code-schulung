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
# SSH key pair — generated automatically, no manual creation required
# ---------------------------------------------------------------------------

resource "tls_private_key" "k8s_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "k8s_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.k8s_key.public_key_openssh

  tags = {
    Name      = "${var.instance_name}-key"
    ManagedBy = "OpenTofu"
  }
}

resource "local_file" "private_key" {
  content         = tls_private_key.k8s_key.private_key_pem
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
# Security Group
# ---------------------------------------------------------------------------

resource "aws_security_group" "k8s_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for K3s single-node Kubernetes cluster"

  # SSH — required by OpenTofu provisioners and for manual access
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  # Kubernetes API server — used by kubectl and the local kubeconfig
  ingress {
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Kubernetes API server"
  }

  # HTTP — Traefik ingress controller (bundled with K3s by default)
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP ingress (Traefik)"
  }

  # HTTPS — Traefik ingress controller
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS ingress (Traefik)"
  }

  # NodePort range — for Kubernetes NodePort services
  ingress {
    from_port   = 30000
    to_port     = 32767
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Kubernetes NodePort service range"
  }

  # All outbound — required for apt-get, image pulls, K3s setup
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
# EC2 Instance — user_data installs K3s at first boot
# ---------------------------------------------------------------------------

resource "aws_instance" "k8s" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.k8s_keypair.key_name
  vpc_security_group_ids = [aws_security_group.k8s_sg.id]

  user_data = <<-EOF
    #!/bin/bash
    set -e
    exec > /var/log/user-data.log 2>&1

    echo "=== Starting K3s installation at $(date) ==="

    # Install K3s — single-node cluster (control-plane + worker in one process).
    # --write-kubeconfig-mode 644: makes /etc/rancher/k3s/k3s.yaml readable by
    # all users so the provisioner can download it without sudo over SSH.
    if [ -n "${var.k3s_version}" ]; then
      curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="${var.k3s_version}" sh -s - \
        --write-kubeconfig-mode 644
    else
      curl -sfL https://get.k3s.io | sh -s - \
        --write-kubeconfig-mode 644
    fi

    # Copy kubeconfig for interactive SSH sessions as the ubuntu user
    mkdir -p /home/ubuntu/.kube
    cp /etc/rancher/k3s/k3s.yaml /home/ubuntu/.kube/config
    chown ubuntu:ubuntu /home/ubuntu/.kube/config

    echo "=== K3s installation complete at $(date) ==="
  EOF

  tags = {
    Name        = var.instance_name
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Elastic IP — stable public address that survives reboots
# ---------------------------------------------------------------------------

resource "aws_eip" "k8s_eip" {
  instance = aws_instance.k8s.id
  domain   = "vpc"

  tags = {
    Name        = "${var.instance_name}-eip"
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Kubeconfig — wait for K3s to be ready, then download and configure locally
# ---------------------------------------------------------------------------

resource "null_resource" "kubeconfig" {
  depends_on = [aws_eip.k8s_eip]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.k8s_key.private_key_pem
    host        = aws_eip.k8s_eip.public_ip
    timeout     = "5m"
  }

  # Step 1 — wait for K3s to finish installing and the node to reach Ready
  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for K3s binary...'",
      "until command -v k3s >/dev/null 2>&1; do sleep 5; done",
      "echo 'K3s binary found — waiting for node Ready...'",
      "until sudo k3s kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 5; done",
      "echo 'K3s node is Ready:'",
      "sudo k3s kubectl get nodes",
    ]
  }

  # Step 2 — download kubeconfig, patch the server address, write to ~/.kube/config
  provisioner "local-exec" {
    command = <<-SH
      set -e
      PUBLIC_IP="${aws_eip.k8s_eip.public_ip}"
      KEY="${path.module}/${var.instance_name}-key.pem"
      KUBECONFIG_LOCAL="${path.module}/${var.instance_name}-kubeconfig.yaml"
      CONTEXT_NAME="${var.instance_name}"

      # Download kubeconfig and replace the loopback address with the public EIP.
      # Also rename context/cluster/user from "default" to the instance name so
      # the entry is identifiable when multiple clusters are configured locally.
      ssh -i "$KEY" \
          -o StrictHostKeyChecking=no \
          -o ConnectTimeout=10 \
          ubuntu@"$PUBLIC_IP" \
          'cat /etc/rancher/k3s/k3s.yaml' \
        | sed "s|https://127.0.0.1:6443|https://$PUBLIC_IP:6443|g" \
        | sed "s/name: default/name: $CONTEXT_NAME/g" \
        | sed "s/cluster: default/cluster: $CONTEXT_NAME/g" \
        | sed "s/user: default/user: $CONTEXT_NAME/g" \
        | sed "s/current-context: default/current-context: $CONTEXT_NAME/g" \
        > "$KUBECONFIG_LOCAL"

      # Write to ~/.kube/config (backup any existing config first)
      mkdir -p "$HOME/.kube"
      [ -f "$HOME/.kube/config" ] && cp "$HOME/.kube/config" "$HOME/.kube/config.bak"
      cp "$KUBECONFIG_LOCAL" "$HOME/.kube/config"
      chmod 600 "$HOME/.kube/config"

      echo "Kubeconfig saved to: $KUBECONFIG_LOCAL"
      echo "Kubeconfig written to: $HOME/.kube/config"
      echo "Active context: $CONTEXT_NAME"
    SH
  }

  triggers = {
    instance_id = aws_instance.k8s.id
    eip_id      = aws_eip.k8s_eip.id
  }
}
