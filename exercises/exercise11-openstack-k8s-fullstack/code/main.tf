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

# ─── SSH KEY PAIR (OpenStack server-side generation) ───────────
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
  description = "k3s cluster + fullstack app"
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

resource "openstack_networking_secgroup_rule_v2" "sg_nodeport" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 30080
  port_range_max    = 30080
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

# ─── INSTANCE + k3s via user_data ──────────────────────────────
resource "openstack_compute_instance_v2" "k3s_node" {
  name         = var.instance_name
  image_id     = local.ubuntu_image_id
  flavor_name  = var.flavor_name
  key_pair     = openstack_compute_keypair_v2.k3s_key.name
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
exec > /var/log/k3s-install.log 2>&1
set -e
echo "=== k3s install started at $(date) ==="

# Enable passwordless sudo for ubuntu user (needed by Terraform remote-exec)
echo "ubuntu ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/ubuntu > /dev/null
sudo chmod 440 /etc/sudoers.d/ubuntu
sudo chown root:root /etc/sudoers.d/ubuntu

echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Fix DNS
sudo systemctl stop systemd-resolved 2>/dev/null || true
sudo systemctl disable systemd-resolved 2>/dev/null || true
sudo rm -f /etc/resolv.conf
sudo tee /etc/resolv.conf <<'DNSEOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
DNSEOF

echo "nameservers: $(cat /etc/resolv.conf)"
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable traefik --write-kubeconfig-mode 644" sh - || {
  echo "k3s install failed. Retrying once..."
  sleep 30
  curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable traefik --write-kubeconfig-mode 644" sh -
}

echo "=== k3s installed. Waiting for API... ==="
for i in $(seq 1 30); do
  if /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q Ready; then break; fi
  echo "Attempt $i/30..."
  sleep 10
done

echo "=== k3s ready at $(date) ==="
EOF

  metadata = { project = var.instance_name, managed_by = "OpenTofu" }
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
    openstack_compute_instance_v2.k3s_node,
    openstack_networking_floatingip_v2.k3s_fip,
    null_resource.build_images,
  ]

  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = openstack_compute_keypair_v2.k3s_key.private_key
    host        = openstack_networking_floatingip_v2.k3s_fip.address
    timeout     = "10m"
  }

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
      "echo 'Waiting for passwordless sudo (cloud-init)...'",
      "until sudo -n true 2>/dev/null; do sleep 5; done",
      "echo 'Waiting for k3s API...'",
      "until sudo -n /usr/local/bin/kubectl get nodes 2>/dev/null | grep -q Ready; do sleep 5; done",
      "echo 'k3s ready. Importing images...'",
      "timeout 180 sudo -n k3s ctr images import /home/ubuntu/fullstack-images.tar 2>&1; echo 'Import exit code:' $?",
      "echo 'Deploying fullstack-app from manifests...'",
      "sudo -n /usr/local/bin/kubectl delete all --all -n fullstack-app 2>/dev/null || true",
      "sudo -n /usr/local/bin/kubectl delete pvc --all -n fullstack-app 2>/dev/null || true",
      "sleep 2",
      "sudo -n /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-namespace.yaml",
      "sleep 3",
      "sudo -n /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-database.yaml",
      "sudo -n /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-backend.yaml",
      "sudo -n /usr/local/bin/kubectl apply -f /home/ubuntu/k8s-frontend.yaml",
      "sleep 30",
      "echo '=== Deployment Status ==='",
      "sudo -n /usr/local/bin/kubectl get pods,svc -n fullstack-app",
      "echo '=== API Test ==='",
      "curl -s http://localhost:30080/api/tasks || echo 'Pods still starting, wait 30s more'",
    ]
  }

  provisioner "local-exec" {
    command = <<-SH
      FIP="${openstack_networking_floatingip_v2.k3s_fip.address}"
      HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '/src/{print $7; exit}')
      sudo iptables -t nat -D PREROUTING -d "$HOST_IP" -p tcp --dport 30080 -j DNAT --to-destination "$FIP:30080" 2>/dev/null || true
      sudo iptables -t nat -D OUTPUT -d "$HOST_IP" -p tcp --dport 30080 -j DNAT --to-destination "$FIP:30080" 2>/dev/null || true
      sudo iptables -t nat -I PREROUTING 1 -d "$HOST_IP" -p tcp --dport 30080 -j DNAT --to-destination "$FIP:30080"
      sudo iptables -t nat -I OUTPUT 1 -d "$HOST_IP" -p tcp --dport 30080 -j DNAT --to-destination "$FIP:30080"
      sudo iptables -C FORWARD -d "$FIP" -p tcp --dport 30080 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD -d "$FIP" -p tcp --dport 30080 -j ACCEPT
      echo "DNAT: $HOST_IP:30080 -> $FIP:30080"
    SH
  }

  triggers = {
    instance_id  = openstack_compute_instance_v2.k3s_node.id
    manifest_sha = sha1(join("", [
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/namespace.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/database.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/backend.yaml"),
      filesha1("${path.module}/../../../simple-fullstack-app/k8s/frontend.yaml"),
    ]))
  }
}