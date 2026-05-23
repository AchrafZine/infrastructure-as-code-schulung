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
  }
}

provider "openstack" {
  auth_url    = var.auth_url
  user_name   = var.os_username
  password    = var.os_password
  tenant_name = var.os_project_name
  insecure    = true
}

# ─────────────────────────────────────────────────────────────
# SECURITY GROUP — allow SSH (22) and HTTP (80) from everywhere
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_secgroup_v2" "web_sg" {
  name        = "basic-web-sg"
  description = "Allow SSH and HTTP from anywhere"
}

resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.web_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.web_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.web_sg.id
}

# ─────────────────────────────────────────────────────────────
# SSH KEY PAIR — auto-generated, private key saved locally
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_keypair_v2" "web_key" {
  name = "basic-web-key"
}

resource "local_sensitive_file" "web_private_key" {
  content         = openstack_compute_keypair_v2.web_key.private_key
  filename        = "${path.module}/basic-web-key.pem"
  file_permission = "0600"
}

# ─────────────────────────────────────────────────────────────
# PORT — explicit port so we can attach the floating IP at
# creation time (avoids the provider v3 missing associate API)
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_port_v2" "web_port" {
  name               = "basic-web-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.web_sg.id]
}

# ─────────────────────────────────────────────────────────────
# FLOATING IP — associated via port_id at creation
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_floatingip_v2" "web_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.web_port.id
}

# ─────────────────────────────────────────────────────────────
# EC2-EQUIVALENT INSTANCE — Ubuntu 22.04 + Apache web server
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_instance_v2" "web_server" {
  name        = "basic-web-server"
  image_id    = var.image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.web_key.name
  # Security groups are applied at the port level

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.web_port.id
  }

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1

echo "=== [$(date -u)] Starting web server setup ==="

# Fix: add hostname to /etc/hosts so sudo doesn't warn
echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Write a simple test page (no internet needed)
mkdir -p /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head><title>OpenTofu OpenStack Test</title></head>
<body>
  <h1>Hello from OpenTofu + OpenStack!</h1>
  <p>Instance: basic-web-server</p>
  <p>OpenStack provider and Tofu are working correctly.</p>
</body>
</html>
HTML

# Create a systemd service using Python3's built-in HTTP server
# Python3 is already present on Ubuntu 22.04 — no apt-get needed
cat > /etc/systemd/system/simple-http.service <<'UNIT'
[Unit]
Description=Simple Python3 HTTP Server (port 80)
After=network.target

[Service]
Type=simple
WorkingDirectory=/var/www/html
ExecStart=/usr/bin/python3 -m http.server 80
Restart=on-failure
User=root

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now simple-http.service

echo "=== [$(date -u)] Python3 HTTP server is up and running on port 80 ==="
EOF

  metadata = {
    project = "basic-ec2-test"
  }
}
