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
  insecure          = true
}

# ─── UBUNTU IMAGE ──────────────────────────────────────────────
resource "openstack_images_image_v2" "ubuntu_2204" {
  count            = var.image_id == "" ? 1 : 0
  name             = "ubuntu-22.04-cloud"
  image_source_url = "https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
  container_format = "bare"
  disk_format      = "qcow2"
  visibility       = "private"
}

locals {
  ubuntu_image_id = var.image_id != "" ? var.image_id : openstack_images_image_v2.ubuntu_2204[0].id
}

# ─── SSH KEY PAIR — OpenStack generates the keypair server-side;
# the private key is saved locally. Pattern proven in exercise4.
# ────────────────────────────────────────────────────────────────
resource "openstack_compute_keypair_v2" "k3s_key" {
  name = "${var.instance_name}-key"
}

resource "local_sensitive_file" "private_key" {
  content         = openstack_compute_keypair_v2.k3s_key.private_key
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0600"
}

# ─── SECURITY GROUP ────────────────────────────────────────────
resource "openstack_networking_secgroup_v2" "k3s_sg" {
  name        = "${var.instance_name}-sg"
  description = "k3s cluster: SSH, HTTP, HTTPS, K8s API"
}

resource "openstack_networking_secgroup_rule_v2" "sg_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k3s_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "sg_http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k3s_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "sg_https" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 443
  port_range_max    = 443
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k3s_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "sg_k8s_api" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 6443
  port_range_max    = 6443
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k3s_sg.id
}

# ─── PORT + FLOATING IP ────────────────────────────────────────
resource "openstack_networking_port_v2" "k3s_port" {
  name               = "${var.instance_name}-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.k3s_sg.id]
}

resource "openstack_networking_floatingip_v2" "k3s_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.k3s_port.id
}

# ─── INSTANCE + k3s installation via user_data ─────────────────
resource "openstack_compute_instance_v2" "k3s_node" {
  name        = var.instance_name
  image_id    = local.ubuntu_image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.k3s_key.name
  config_drive = true

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.k3s_port.id
  }

  user_data = <<EOF
#!/bin/bash
set -e
exec > /var/log/k3s-install.log 2>&1

echo "=== k3s install started at $(date) ==="
echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Fix DNS (DevStack metadata API blocks default DNS)
sudo systemctl stop systemd-resolved 2>/dev/null || true
sudo systemctl disable systemd-resolved 2>/dev/null || true
sudo rm -f /etc/resolv.conf
sudo tee /etc/resolv.conf <<'DNSEOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
DNSEOF

# Install k3s
export INSTALL_K3S_EXEC="--disable traefik --write-kubeconfig-mode 644"
curl -sfL https://get.k3s.io | sh -

# Wait for node to be Ready (max 5 min)
for i in $(seq 1 30); do
  if /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q Ready; then
    echo "k3s node Ready after $((i*10))s"
    break
  fi
  echo "Waiting for k3s... attempt $i/30"
  sleep 10
done

# Create test namespace + deployment
/usr/local/bin/kubectl create namespace test 2>/dev/null || true
/usr/local/bin/kubectl create deployment nginx-test --image=nginx:alpine -n test 2>/dev/null || true
/usr/local/bin/kubectl expose deployment nginx-test --port=80 -n test 2>/dev/null || true

echo "=== k3s installed and ready at $(date) ==="
EOF

  metadata = { project = var.instance_name, managed_by = "OpenTofu" }
}