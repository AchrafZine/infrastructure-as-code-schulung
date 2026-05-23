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

# ---------------------------------------------------------------------------
# Provider — all credentials come from variables.tf / terraform.tfvars.
# No need to source the openrc file; the defaults work out of the box for
# the standard DevStack / Hs Worms OpenStack environment.
# ---------------------------------------------------------------------------

provider "openstack" {
  auth_url            = var.auth_url
  user_name           = var.os_username
  password            = var.os_password
  tenant_name         = var.os_project_name
  user_domain_id      = var.os_user_domain_id      # required for Keystone v3
  project_domain_id   = var.os_project_domain_id   # required for Keystone v3
  region              = var.os_region_name
  insecure            = true # skip TLS verification (DevStack / self-signed certs)
}

# ---------------------------------------------------------------------------
# Local values
# ---------------------------------------------------------------------------

locals {
  # Default app source: the simple-fullstack-app sitting two levels up from
  # this module (i.e. infrastructure-as-code-schulung/simple-fullstack-app).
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
# SSH key pair — generated locally so both private AND public key are known
# at plan time.  The public key is registered with OpenStack AND injected
# directly into user_data (cloud-config), which means cloud-init can inject
# the key even when the Nova metadata API (169.254.169.254) is unreachable.
# This pattern is identical to the AWS version of this module.
# ---------------------------------------------------------------------------

resource "tls_private_key" "fullstack_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "openstack_compute_keypair_v2" "fullstack_key" {
  name       = "${var.instance_name}-key"
  public_key = tls_private_key.fullstack_key.public_key_openssh
}

# Save the private key locally so you can SSH into the instance
resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.fullstack_key.private_key_pem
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
# Instance — minimal user_data: just fixes the hostname so sudo works.
#
# WHY NO DOCKER IN user_data:
#   In a DevStack / lab environment user_data runs in the background with no
#   visible output.  If DNS or network is not ready at boot time the install
#   fails silently and OpenTofu waits forever.  Instead, everything is done
#   inside the remote-exec provisioner below where output is streamed live to
#   the console — exactly the same pattern used by the AWS version.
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

  # config_drive = true delivers user_data and the SSH key via a local block
  # device (a small ISO attached to the VM) instead of the Nova metadata API
  # (169.254.169.254).  This makes key injection reliable even when the
  # OVN/Neutron metadata proxy is slow or temporarily unavailable at boot.
  config_drive = true

  # cloud-config: inject the SSH public key for the ubuntu user AND fix
  # /etc/hosts so sudo doesn't warn "unable to resolve host".
  # The public key is written directly here — no dependency on the metadata API.
  user_data = <<-EOF
#cloud-config
ssh_authorized_keys:
  - ${trimspace(tls_private_key.fullstack_key.public_key_openssh)}

runcmd:
  - echo "127.0.1.1 $(hostname)" >> /etc/hosts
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
#
# All output (DNS fix, apt-get, Docker install, docker compose) is streamed
# live to the console — you see exactly what is happening at every step.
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
    private_key = tls_private_key.fullstack_key.private_key_pem
    host        = openstack_networking_floatingip_v2.fullstack_fip.address
    timeout     = "5m"
  }

  # Step 1 — fix DNS, install Docker, prepare app directory
  # All commands stream live to the console so you can watch the progress.
  provisioner "remote-exec" {
    inline = [
      # ── Fix DNS ──────────────────────────────────────────────────────────
      # Ubuntu 22.04 creates /etc/resolv.conf as a symlink to systemd-resolved
      # which may not resolve external names in a DevStack environment.
      # We replace it with a real file using the VM's gateway (OpenStack router
      # running dnsmasq) as the primary nameserver.
      "echo '=== [1/5] Fixing DNS ==='",
      "sudo systemctl stop systemd-resolved 2>/dev/null || true",
      "sudo systemctl disable systemd-resolved 2>/dev/null || true",
      "sudo rm -f /etc/resolv.conf",
      "GATEWAY=$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')",
      "echo \"Gateway / primary DNS: $GATEWAY\"",
      "{ [ -n \"$GATEWAY\" ] && echo \"nameserver $GATEWAY\"; echo 'nameserver 8.8.8.8'; echo 'nameserver 1.1.1.1'; } | sudo tee /etc/resolv.conf",

      # ── Wait for apt lock (unattended-upgrades runs at first boot) ────────
      "echo '=== [2/5] Waiting for apt lock ==='",
      "while sudo fuser /var/lib/apt/lists/lock /var/cache/apt/archives/lock /var/lib/dpkg/lock* >/dev/null 2>&1; do echo 'apt is locked, waiting 5s...'; sleep 5; done",
      "echo 'apt lock released'",

      # ── Install prerequisites ─────────────────────────────────────────────
      "echo '=== [3/5] Installing prerequisites ==='",
      "sudo apt-get update -y",
      "sudo apt-get install -y ca-certificates curl gnupg",

      # ── Add Docker APT repository ─────────────────────────────────────────
      "echo '=== [4/5] Adding Docker repository ==='",
      "sudo install -m 0755 -d /etc/apt/keyrings",
      "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg",
      "sudo chmod a+r /etc/apt/keyrings/docker.gpg",
      ". /etc/os-release && echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",

      # ── Install Docker Engine ─────────────────────────────────────────────
      "echo '=== [5/5] Installing Docker Engine ==='",
      "sudo apt-get update -y",
      "sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",
      "sudo systemctl enable docker",
      "sudo systemctl start docker",
      "sudo usermod -aG docker ubuntu",
      "sudo docker version",
      "echo '=== Docker is ready ==='",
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
      "echo 'Building and starting Docker containers...'",
      "sudo docker compose up -d --build ${var.compose_services}",
      "echo 'Services started:'",
      "sudo docker compose ps",
    ]
  }

  # Step 4 — set up host-level DNAT so the app is reachable via the DevStack
  # host's real IP (172.17.7.10) from any machine on the university network.
  # The floating IP (172.24.4.x) is only routable from the DevStack host itself.
  provisioner "local-exec" {
    command = <<-SH
      FIP="${openstack_networking_floatingip_v2.fullstack_fip.address}"
      HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '/src/{print $7; exit}')
      # Remove any old DNAT rules for this app
      sudo iptables-save | grep "DNAT.*8080\|DNAT.*3000" | sed 's/^-A/-D/' | while read rule; do sudo iptables -t nat $rule 2>/dev/null; done || true
      # Add fresh rules for the current floating IP
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 8080 -j DNAT --to-destination "$FIP:8080"
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 3000 -j DNAT --to-destination "$FIP:3000"
      sudo iptables -I FORWARD -d "$FIP" -p tcp -m multiport --dports 8080,3000 -j ACCEPT
      echo "DNAT rules set: $HOST_IP:8080 → $FIP:8080"
    SH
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
    private_key = tls_private_key.fullstack_key.private_key_pem
    host        = openstack_networking_floatingip_v2.fullstack_fip.address
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo '=== [1/5] Fixing DNS ==='",
      "sudo systemctl stop systemd-resolved 2>/dev/null || true",
      "sudo systemctl disable systemd-resolved 2>/dev/null || true",
      "sudo rm -f /etc/resolv.conf",
      "GATEWAY=$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')",
      "{ [ -n \"$GATEWAY\" ] && echo \"nameserver $GATEWAY\"; echo 'nameserver 8.8.8.8'; echo 'nameserver 1.1.1.1'; } | sudo tee /etc/resolv.conf",
      "echo '=== [2/5] Waiting for apt lock ==='",
      "while sudo fuser /var/lib/apt/lists/lock /var/cache/apt/archives/lock /var/lib/dpkg/lock* >/dev/null 2>&1; do sleep 5; done",
      "echo '=== [3/5] Installing prerequisites ==='",
      "sudo apt-get update -y",
      "sudo apt-get install -y ca-certificates curl gnupg git",
      "echo '=== [4/5] Adding Docker repository ==='",
      "sudo install -m 0755 -d /etc/apt/keyrings",
      "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg",
      "sudo chmod a+r /etc/apt/keyrings/docker.gpg",
      ". /etc/os-release && echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",
      "echo '=== [5/5] Installing Docker Engine ==='",
      "sudo apt-get update -y",
      "sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",
      "sudo systemctl enable docker",
      "sudo systemctl start docker",
      "sudo usermod -aG docker ubuntu",
      "sudo docker version",
      "echo '=== Docker is ready ==='",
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
