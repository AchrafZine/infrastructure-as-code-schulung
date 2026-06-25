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
  auth_url          = var.auth_url
  user_name         = var.os_username
  password          = var.os_password
  tenant_name       = var.os_project_name
  user_domain_id    = var.os_user_domain_id
  project_domain_id = var.os_project_domain_id
  region            = var.os_region_name
  insecure          = true # skip TLS verification (common for DevStack / self-signed certs)
}

# ---------------------------------------------------------------------------
# Local values
# ---------------------------------------------------------------------------

locals {
  app_source_path = var.app_source_path != "" ? var.app_source_path : "${path.module}/../../simple-fullstack-app"
}

# ---------------------------------------------------------------------------
# Security Group
# ---------------------------------------------------------------------------

resource "openstack_networking_secgroup_v2" "fullstack_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for fullstack app (Angular + Node.js + PostgreSQL)"
}

resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "app_port" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 8080
  port_range_max    = 8080
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "backend_port" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 3000
  port_range_max    = 3000
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.fullstack_sg.id
}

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

resource "local_sensitive_file" "private_key" {
  content         = openstack_compute_keypair_v2.fullstack_key.private_key
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0600"
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------

resource "openstack_networking_port_v2" "fullstack_port" {
  name               = "${var.instance_name}-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.fullstack_sg.id]
}

resource "openstack_networking_floatingip_v2" "fullstack_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.fullstack_port.id
}

# ---------------------------------------------------------------------------
# Instance — user_data installs Docker only; app deployment is done below
# via provisioners so it can copy local files cleanly.
# ---------------------------------------------------------------------------

resource "openstack_compute_instance_v2" "fullstack_app" {
  name         = var.instance_name
  image_id     = var.image_id
  flavor_name  = var.flavor_name
  key_pair     = openstack_compute_keypair_v2.fullstack_key.name
  config_drive = true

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

# Fix DNS — prepend Google/Cloudflare nameservers so apt can resolve
# (systemd-resolved on this cloud image flakes; don't disable it though
#  because other systemd units depend on it for boot ordering)
sed -i '1s/^/nameserver 8.8.8.8\nnameserver 1.1.1.1\n/' /etc/resolv.conf 2>/dev/null || {
  cp /etc/resolv.conf /etc/resolv.conf.bak 2>/dev/null || true
  echo "nameserver 8.8.8.8" > /etc/resolv.conf
  echo "nameserver 1.1.1.1" >> /etc/resolv.conf
}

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
# ---------------------------------------------------------------------------

resource "null_resource" "deploy_from_local" {
  count = var.git_repo_url == "" ? 1 : 0

  depends_on = [
    openstack_networking_floatingip_v2.fullstack_fip,
    openstack_compute_instance_v2.fullstack_app,
  ]

  # Use floating IP — it IS reachable from the DevStack host
  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = openstack_compute_keypair_v2.fullstack_key.private_key
    host        = openstack_networking_floatingip_v2.fullstack_fip.address
    timeout     = "10m"
    # SSH host key changes on every new instance; don't validate it
    host_key    = ""
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for Docker to become available...'",
      "until sudo docker info > /dev/null 2>&1; do sleep 5; done",
      "echo 'Docker is ready'",
      "mkdir -p /home/ubuntu/app",
    ]
  }

  provisioner "file" {
    source      = "${local.app_source_path}/"
    destination = "/home/ubuntu/app"
  }

  provisioner "remote-exec" {
    inline = [
      "cd /home/ubuntu/app",
      "sudo docker compose up -d --build ${var.compose_services}",
      "echo 'Services started:'",
      "sudo docker compose ps",
    ]
  }

  triggers = {
    instance_id      = openstack_compute_instance_v2.fullstack_app.id
    fip_address      = openstack_networking_floatingip_v2.fullstack_fip.address
    compose_services = var.compose_services
  }
}

# ---------------------------------------------------------------------------
# App deployment — Option B: clone from a Git repository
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
    timeout     = "10m"
    host_key    = ""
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