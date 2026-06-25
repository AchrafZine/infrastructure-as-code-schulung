terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.0"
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

resource "openstack_networking_secgroup_rule_v2" "http_8081" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 8081
  port_range_max    = 8081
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
# SSH KEY PAIR — generated locally so public key is known at
# plan time. Pattern from fullstack-app-openstack-deployen.
# ─────────────────────────────────────────────────────────────
resource "tls_private_key" "web_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "openstack_compute_keypair_v2" "web_key" {
  name       = "basic-web-key"
  public_key = tls_private_key.web_key.public_key_openssh
}

resource "local_sensitive_file" "web_private_key" {
  content         = tls_private_key.web_key.private_key_pem
  filename        = "${path.module}/basic-web-key.pem"
  file_permission = "0600"
}

# ─────────────────────────────────────────────────────────────
# PORT — explicit port to attach floating IP at creation time
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_port_v2" "web_port" {
  name               = "basic-web-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.web_sg.id]
}

# ─────────────────────────────────────────────────────────────
# FLOATING IP
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_floatingip_v2" "web_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.web_port.id
}

# ─────────────────────────────────────────────────────────────
# INSTANCE — Ubuntu 22.04 + Python3 HTTP server (port 80)
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_instance_v2" "web_server" {
  name        = "basic-web-server"
  image_id    = var.image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.web_key.name

  config_drive = true

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.web_port.id
  }

  # cloud-config with write_files (no nested heredocs → YAML-safe).
  # SSH key injected directly — no metadata API dependency.
  user_data = <<-EOF
#cloud-config
ssh_authorized_keys:
  - ${trimspace(tls_private_key.web_key.public_key_openssh)}

write_files:
  - path: /var/www/html/index.html
    content: |
      <!DOCTYPE html>
      <html>
      <head><title>OpenTofu OpenStack Test</title></head>
      <body>
        <h1>Hello from OpenTofu + OpenStack!</h1>
        <p>Instance: basic-web-server</p>
        <p>OpenStack provider and Tofu are working correctly.</p>
      </body>
      </html>

  - path: /etc/systemd/system/simple-http.service
    content: |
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

runcmd:
  - echo "127.0.1.1 $(hostname)" >> /etc/hosts
  - systemctl daemon-reload
  - systemctl enable --now simple-http.service
EOF

  metadata = {
    project = "basic-ec2-test"
  }
}

# ─────────────────────────────────────────────────────────────
# DNAT — forward host IP traffic to the floating IP so the web
# server is reachable from any machine on the university network
# (not just from the DevStack host itself).
# ─────────────────────────────────────────────────────────────
resource "null_resource" "dnat" {
  depends_on = [
    openstack_networking_floatingip_v2.web_fip,
    openstack_compute_instance_v2.web_server,
  ]

  provisioner "local-exec" {
    command = "FIP=${openstack_networking_floatingip_v2.web_fip.address} HOST_IP=172.17.7.10; sudo iptables -t nat -D PREROUTING -d $HOST_IP -p tcp --dport 8081 -j DNAT --to-destination $FIP:80 2>/dev/null; sudo iptables -t nat -D OUTPUT -d $HOST_IP -p tcp --dport 8081 -j DNAT --to-destination $FIP:80 2>/dev/null; sudo iptables -t nat -I PREROUTING 1 -d $HOST_IP -p tcp --dport 8081 -j DNAT --to-destination $FIP:80; sudo iptables -t nat -I OUTPUT 1 -d $HOST_IP -p tcp --dport 8081 -j DNAT --to-destination $FIP:80; sudo iptables -C FORWARD -d $FIP -p tcp --dport 80 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD -d $FIP -p tcp --dport 80 -j ACCEPT; echo DNAT: $HOST_IP:8081 -> $FIP:80"
  }

  triggers = {
    fip_address = openstack_networking_floatingip_v2.web_fip.address
  }
}
