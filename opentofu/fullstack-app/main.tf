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
# Local values
# ---------------------------------------------------------------------------

locals {
  # Default app source: the simple-fullstack-app sitting two levels up from
  # this module (i.e. /home/junior/simple-fullstack-app).
  # Override with var.app_source_path if needed.
  app_source_path = var.app_source_path != "" ? var.app_source_path : "${path.module}/../../simple-fullstack-app"
}

# ---------------------------------------------------------------------------
# SSH key pair — generated automatically, no manual creation required
# ---------------------------------------------------------------------------

# Generate an RSA 4096-bit private key in memory
resource "tls_private_key" "fullstack_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the public key in AWS so EC2 can inject it into the instance
resource "aws_key_pair" "fullstack_keypair" {
  key_name   = "${var.instance_name}-key"
  public_key = tls_private_key.fullstack_key.public_key_openssh

  tags = {
    Name      = "${var.instance_name}-key"
    ManagedBy = "OpenTofu"
  }
}

# Save the private key locally so you can SSH into the instance
resource "local_file" "private_key" {
  content         = tls_private_key.fullstack_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0400" # owner read-only (required by SSH)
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

resource "aws_security_group" "fullstack_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for fullstack app (Angular + Node.js + PostgreSQL)"

  # SSH — needed by OpenTofu provisioners and for manual access
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  # HTTP — open for future nginx reverse-proxy or port-80 remapping
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP access"
  }

  # Port 8080 — frontend Angular app (docker-compose.yml maps host:8080 → container:80)
  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Angular frontend (Docker Compose default)"
  }

  # All outbound — required for apt-get, Docker image pulls, etc.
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
# EC2 Instance — user_data only installs Docker; app deployment is done
# below via provisioners so it can copy local files cleanly.
# ---------------------------------------------------------------------------

resource "aws_instance" "fullstack_app" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.fullstack_keypair.key_name
  vpc_security_group_ids = [aws_security_group.fullstack_sg.id]

  user_data = <<-EOF
    #!/bin/bash
    set -e
    exec > /var/log/user-data.log 2>&1

    echo "=== Starting Docker installation at $(date) ==="

    apt-get update -y
    apt-get upgrade -y
    apt-get install -y ca-certificates curl gnupg git

    # Add Docker's official GPG key and repository
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

    # Install Docker Engine and the Compose plugin
    apt-get update -y
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    systemctl enable docker
    systemctl start docker

    # Allow the ubuntu user to run Docker without sudo
    usermod -aG docker ubuntu

    echo "=== Docker installation complete at $(date) ==="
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

resource "aws_eip" "fullstack_eip" {
  instance = aws_instance.fullstack_app.id
  domain   = "vpc"

  tags = {
    Name        = "${var.instance_name}-eip"
    Environment = var.environment
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# App deployment — Option A: copy from local machine (default)
# Active when git_repo_url is empty (the default).
# ---------------------------------------------------------------------------

resource "null_resource" "deploy_from_local" {
  count = var.git_repo_url == "" ? 1 : 0

  depends_on = [aws_eip.fullstack_eip, aws_key_pair.fullstack_keypair]

  # Retry SSH for up to 5 minutes while the instance boots
  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.fullstack_key.private_key_pem
    host        = aws_eip.fullstack_eip.public_ip
    timeout     = "5m"
  }

  # Step 1 — wait for Docker to be fully up, then create the app directory
  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for Docker to become available...'",
      "until sudo docker info > /dev/null 2>&1; do sleep 5; done",
      "echo 'Docker is ready'",
      "mkdir -p /home/ubuntu/app",
    ]
  }

  # Step 2 — copy the local app source tree to the instance
  provisioner "file" {
    source      = "${local.app_source_path}/"
    destination = "/home/ubuntu/app"
  }

  # Step 3 — build images and start the selected services
  # compose_services is appended as-is: empty = all services, or e.g. "backend database"
  provisioner "remote-exec" {
    inline = [
      "cd /home/ubuntu/app",
      "sudo docker compose up -d --build ${var.compose_services}",
      "echo 'Services started:'",
      "sudo docker compose ps",
    ]
  }

  # Re-deploy whenever a new instance is created or the service selection changes
  triggers = {
    instance_id      = aws_instance.fullstack_app.id
    eip_id           = aws_eip.fullstack_eip.id
    compose_services = var.compose_services
  }
}

# ---------------------------------------------------------------------------
# App deployment — Option B: clone from a Git repository
# Active when git_repo_url is set to a non-empty value.
# ---------------------------------------------------------------------------

resource "null_resource" "deploy_from_git" {
  count = var.git_repo_url != "" ? 1 : 0

  depends_on = [aws_eip.fullstack_eip, aws_key_pair.fullstack_keypair]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.fullstack_key.private_key_pem
    host        = aws_eip.fullstack_eip.public_ip
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for Docker...'",
      "until sudo docker info > /dev/null 2>&1; do sleep 5; done",
      "echo 'Docker is ready'",
      "git clone '${var.git_repo_url}' /home/ubuntu/app",
      "cd /home/ubuntu/app",
      "sudo docker compose up -d --build ${var.compose_services}",
      "echo 'Services started:'",
      "sudo docker compose ps",
    ]
  }

  triggers = {
    instance_id  = aws_instance.fullstack_app.id
    eip_id       = aws_eip.fullstack_eip.id
    git_repo_url = var.git_repo_url
  }
}
