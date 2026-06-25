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

# ─── AMI ────────────────────────────────────────────────────────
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
  description = "k3s cluster + fullstack app: SSH, HTTP, K8s API"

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
    description = "Frontend NodePort"
    from_port   = 30080
    to_port     = 30080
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

# ─── EC2 + k3s ─────────────────────────────────────────────────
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
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable traefik --write-kubeconfig-mode 644" sh -
until /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q Ready; do echo "Waiting for k3s..."; sleep 5; done
echo "=== k3s ready at $(date) ==="
EOF

  tags = { Name = var.instance_name, ManagedBy = "OpenTofu" }
}

# ─── ELASTIC IP ─────────────────────────────────────────────────
resource "aws_eip" "k3s_eip" {
  instance = aws_instance.k3s_node.id
  domain   = "vpc"
  tags     = { Name = "${var.instance_name}-eip", ManagedBy = "OpenTofu" }
}

# ─── BUILD DOCKER IMAGES ───────────────────────────────────────
resource "null_resource" "build_images" {
  triggers = {
    backend_sha  = filesha1("${path.module}/../../../simple-fullstack-app/backend/Dockerfile")
    frontend_sha = filesha1("${path.module}/../../../simple-fullstack-app/frontend/Dockerfile")
    backend_js   = filesha1("${path.module}/../../../simple-fullstack-app/backend/index.js")
  }

  provisioner "local-exec" {
    working_dir = "${path.module}/../../../simple-fullstack-app"
    command     = <<-EOT
      sudo docker build -t fullstack-backend:latest ./backend
      sudo docker build -t fullstack-frontend:latest ./frontend
      sudo docker save fullstack-backend:latest fullstack-frontend:latest -o /tmp/fullstack-images.tar
      sudo chmod 644 /tmp/fullstack-images.tar
    EOT
  }
}

# ─── DEPLOY TO K3S ─────────────────────────────────────────────
resource "null_resource" "deploy_k8s" {
  depends_on = [
    aws_instance.k3s_node,
    aws_eip.k3s_eip,
    null_resource.build_images,
  ]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.k3s_key.private_key_pem
    host        = aws_eip.k3s_eip.public_ip
    timeout     = "10m"
  }

  # Upload images and k8s manifests
  provisioner "file" {
    source      = "/tmp/fullstack-images.tar"
    destination = "/home/ubuntu/fullstack-images.tar"
  }

  provisioner "file" {
    source      = "${path.module}/../../../simple-fullstack-app/k8s/namespace.yaml"
    destination = "/home/ubuntu/k8s-namespace.yaml"
  }
  provisioner "file" {
    source      = "${path.module}/../../../simple-fullstack-app/k8s/database.yaml"
    destination = "/home/ubuntu/k8s-database.yaml"
  }
  provisioner "file" {
    source      = "${path.module}/../../../simple-fullstack-app/k8s/backend.yaml"
    destination = "/home/ubuntu/k8s-backend.yaml"
  }
  provisioner "file" {
    source      = "${path.module}/../../../simple-fullstack-app/k8s/frontend.yaml"
    destination = "/home/ubuntu/k8s-frontend.yaml"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for k3s API...'",
      "until sudo /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q Ready; do sleep 5; done",
      "echo 'k3s ready. Importing images...'",
      "sudo /usr/local/bin/k3s ctr images import /home/ubuntu/fullstack-images.tar",
      "echo 'Deploying fullstack-app from manifests...'",
      "sudo /usr/local/bin/kubectl delete all --all -n fullstack-app 2>/dev/null || true",
      "sudo /usr/local/bin/kubectl delete pvc --all -n fullstack-app 2>/dev/null || true",
      "sleep 2",
      "sudo /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-namespace.yaml",
      "sleep 3",
      "sudo /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-database.yaml",
      "sudo /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-backend.yaml",
      "sudo /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-frontend.yaml",
      "sleep 30",
      "echo '=== Deployment Status ==='",
      "sudo /usr/local/bin/kubectl get pods,svc -n fullstack-app",
      "echo '=== API Test ==='",
      "curl -s http://localhost:30080/api/tasks || echo 'Pods still starting, wait 30s more and try again'",
    ]
  }

  triggers = {
    instance_id  = aws_instance.k3s_node.id
    manifest_sha = sha1(join("", [
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/namespace.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/database.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/backend.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/frontend.yaml"),
    ]))
  }
}