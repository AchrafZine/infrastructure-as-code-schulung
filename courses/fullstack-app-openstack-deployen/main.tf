terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.0"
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

provider "openstack" {
  auth_url    = var.auth_url
  user_name   = var.os_username
  password    = var.os_password
  tenant_name = var.os_project_name
  insecure    = true # skip TLS verification (common for DevStack / self-signed certs)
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
# Security Group — OpenStack uses a group resource + separate rule resources
# ---------------------------------------------------------------------------

resource "openstack_networking_secgroup_v2" "fullstack_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for fullstack app (Angular + Node.js + PostgreSQL)"
}

# SSH — required by OpenTofu provisioners and for manual access
resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

# HTTP — open for future reverse-proxy or port-80 remapping
resource "openstack_networking_secgroup_rule_v2" "http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

# Port 8080 — Angular frontend (docker-compose.yml maps host:8080 → container:80)
resource "openstack_networking_secgroup_rule_v2" "app_port" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 8080
  port_range_max    = 8080
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

# ICMP — allows ping for connectivity testing
resource "openstack_networking_secgroup_rule_v2" "icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

# ---------------------------------------------------------------------------
# SSH key pair — OpenStack generates the key pair server-side and returns
# the private key. No separate TLS provider needed.
# ---------------------------------------------------------------------------

resource "openstack_compute_keypair_v2" "fullstack_key" {
  name = "${var.instance_name}-key"
}

# Save the private key locally so you can SSH into the instance
resource "local_sensitive_file" "private_key" {
  content         = openstack_compute_keypair_v2.fullstack_key.private_key
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0600"
}

# ---------------------------------------------------------------------------
# Network port — explicit port so the floating IP can be associated at
# creation time (avoids missing associate API in provider v3).
# Security groups are applied here at the port level, not the instance level.
# ---------------------------------------------------------------------------

resource "openstack_networking_port_v2" "fullstack_port" {
  name               = "${var.instance_name}-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.fullstack_sg.id]
}

# ---------------------------------------------------------------------------
# Floating IP — public address associated to the port (survives reboots)
# ---------------------------------------------------------------------------

resource "openstack_networking_floatingip_v2" "fullstack_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.fullstack_port.id
}

# ---------------------------------------------------------------------------
# Instance — user_data installs Docker only; app deployment is done below
# via provisioners so it can copy local files cleanly.
# ---------------------------------------------------------------------------

resource "openstack_compute_instance_v2" "fullstack_app" {
  name        = var.instance_name
  image_id    = var.image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.fullstack_key.name

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.fullstack_port.id
  }

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1

echo "=== [$(date -u)] Starting Docker installation ==="

# Fix: add hostname to /etc/hosts so sudo doesn't produce warnings
echo "127.0.1.1 $(hostname)" >> /etc/hosts

apt-get update -y
apt-get upgrade -y
apt-get install -y ca-certificates curl gnupg git

# Add Docker's official GPG key and APT repository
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

echo "=== [$(date -u)] Docker installation complete ==="
EOF

  metadata = {
    project     = var.instance_name
    environment = var.environment
    managed_by  = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# App deployment — Option A: copy from local machine (default)
# Active when git_repo_url is empty (the default).
# ---------------------------------------------------------------------------

resource "null_resource" "deploy_from_local" {
  count = var.git_repo_url == "" ? 1 : 0

  depends_on = [
    openstack_networking_floatingip_v2.fullstack_fip,
    openstack_compute_instance_v2.fullstack_app,
  ]

  # Retry SSH for up to 5 minutes while the instance boots
  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = openstack_compute_keypair_v2.fullstack_key.private_key
    host        = openstack_networking_floatingip_v2.fullstack_fip.address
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
    instance_id      = openstack_compute_instance_v2.fullstack_app.id
    fip_address      = openstack_networking_floatingip_v2.fullstack_fip.address
    compose_services = var.compose_services
  }
}

# ---------------------------------------------------------------------------
# App deployment — Option B: clone from a Git repository
# Active when git_repo_url is set to a non-empty value.
# ---------------------------------------------------------------------------

resource "null_resource" "deploy_from_git" {
  count = var.git_repo_url != "" ? 1 : 0

  depends_on = [
    openstack_networking_floatingip_v2.fullstack_fip,
    openstack_compute_instance_v2.fullstack_app,
  ]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = openstack_compute_keypair_v2.fullstack_key.private_key
    host        = openstack_networking_floatingip_v2.fullstack_fip.address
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
    instance_id  = openstack_compute_instance_v2.fullstack_app.id
    fip_address  = openstack_networking_floatingip_v2.fullstack_fip.address
    git_repo_url = var.git_repo_url
  }
}
