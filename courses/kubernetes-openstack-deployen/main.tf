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
  auth_url          = var.auth_url
  user_name         = var.os_username
  password          = var.os_password
  tenant_name       = var.os_project_name
  user_domain_id    = var.os_user_domain_id    # required for Keystone v3
  project_domain_id = var.os_project_domain_id # required for Keystone v3
  region            = var.os_region_name
  insecure          = true # skip TLS verification (DevStack / self-signed certs)
}

# ---------------------------------------------------------------------------
# Security Group — OpenStack uses a group resource + separate rule resources
# ---------------------------------------------------------------------------

resource "openstack_networking_secgroup_v2" "k8s_sg" {
  name        = "${var.instance_name}-sg"
  description = "Security group for K3s single-node Kubernetes cluster"
}

# SSH — required by OpenTofu provisioners and for manual access
resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# Kubernetes API server — used by kubectl and the local kubeconfig
resource "openstack_networking_secgroup_rule_v2" "k8s_api" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 6443
  port_range_max    = 6443
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# HTTP — Traefik ingress controller (bundled with K3s by default)
resource "openstack_networking_secgroup_rule_v2" "http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# HTTPS — Traefik ingress controller
resource "openstack_networking_secgroup_rule_v2" "https" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 443
  port_range_max    = 443
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# NodePort range — for Kubernetes NodePort services
resource "openstack_networking_secgroup_rule_v2" "nodeport" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 30000
  port_range_max    = 32767
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# ICMP — allows ping for connectivity testing
resource "openstack_networking_secgroup_rule_v2" "icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.k8s_sg.id
}

# ---------------------------------------------------------------------------
# SSH key pair — generated locally so both private AND public key are known
# at plan time.  The public key is registered with OpenStack AND injected
# directly into user_data (cloud-config), which means cloud-init can inject
# the key even when the Nova metadata API (169.254.169.254) is unreachable.
# This pattern is identical to the AWS / fullstack-app OpenStack module.
# ---------------------------------------------------------------------------

resource "tls_private_key" "k8s_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "openstack_compute_keypair_v2" "k8s_key" {
  name       = "${var.instance_name}-key"
  public_key = tls_private_key.k8s_key.public_key_openssh
}

# Save the private key locally so you can SSH into the instance
resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.k8s_key.private_key_pem
  filename        = "${path.module}/${var.instance_name}-key.pem"
  file_permission = "0600"
}

# ---------------------------------------------------------------------------
# Network port — explicit port so the floating IP can be associated at
# creation time (avoids missing associate API in provider v3).
# Security groups are applied here at the port level, not the instance level.
# ---------------------------------------------------------------------------

resource "openstack_networking_port_v2" "k8s_port" {
  name               = "${var.instance_name}-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.k8s_sg.id]
}

# ---------------------------------------------------------------------------
# Floating IP — public address associated to the port (survives reboots)
# ---------------------------------------------------------------------------

resource "openstack_networking_floatingip_v2" "k8s_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.k8s_port.id
}

# ---------------------------------------------------------------------------
# K3s install command — built once and reused in the remote-exec below.
# --write-kubeconfig-mode 644: makes /etc/rancher/k3s/k3s.yaml readable by
#   all users so the provisioner can download it without sudo over SSH.
# --tls-san <ip>: adds extra Subject Alternative Names to the API server
#   certificate so kubectl works both via the floating IP (from the DevStack
#   host) AND via the DevStack host IP (from the university network, via DNAT)
#   without certificate validation errors.
# ---------------------------------------------------------------------------

locals {
  k3s_install_args = join(" ", [
    "--write-kubeconfig-mode 644",
    "--tls-san ${openstack_networking_floatingip_v2.k8s_fip.address}",
    "--tls-san ${var.devstack_host_ip}",
  ])

  k3s_install_cmd = var.k3s_version != "" ? "INSTALL_K3S_VERSION=\"${var.k3s_version}\" sh -s - ${local.k3s_install_args}" : "sh -s - ${local.k3s_install_args}"
}

# ---------------------------------------------------------------------------
# Instance — minimal user_data: just fixes the hostname so sudo works.
#
# WHY NO K3S IN user_data:
#   In a DevStack / lab environment user_data runs in the background with no
#   visible output.  If DNS or network is not ready at boot time the K3s
#   installer (curl | sh) fails silently and OpenTofu waits forever.  Instead,
#   K3s is installed inside the remote-exec provisioner below where output is
#   streamed live to the console — exactly the same pattern used by the
#   fullstack-app OpenStack module for the Docker installation.
# ---------------------------------------------------------------------------

resource "openstack_compute_instance_v2" "k8s" {
  name        = var.instance_name
  image_id    = var.image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.k8s_key.name

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.k8s_port.id
  }

  # config_drive = true delivers user_data and the SSH key via a local block
  # device (a small ISO attached to the VM) instead of the Nova metadata API
  # (169.254.169.254). This makes key injection reliable even when the
  # OVN/Neutron metadata proxy is slow or temporarily unavailable at boot.
  config_drive = true

  # cloud-config: inject the SSH public key for the ubuntu user AND fix
  # /etc/hosts so sudo doesn't warn "unable to resolve host".
  user_data = <<-EOF
#cloud-config
ssh_authorized_keys:
  - ${trimspace(tls_private_key.k8s_key.public_key_openssh)}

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
# K3s installation + kubeconfig setup
#
# All output (DNS fix, K3s install, node-ready check) is streamed live to
# the console — you see exactly what is happening at every step.
# ---------------------------------------------------------------------------

resource "null_resource" "k3s_setup" {
  depends_on = [
    openstack_networking_floatingip_v2.k8s_fip,
    openstack_compute_instance_v2.k8s,
  ]

  # Retry SSH for up to 5 minutes while the instance boots
  connection {
    type        = "ssh"
    user        = "ubuntu"
    private_key = tls_private_key.k8s_key.private_key_pem
    host        = openstack_networking_floatingip_v2.k8s_fip.address
    timeout     = "5m"
  }

  # Step 1 — fix DNS, install K3s, wait for the node to become Ready
  provisioner "remote-exec" {
    inline = [
      # ── Fix DNS ──────────────────────────────────────────────────────────
      # Ubuntu 22.04 creates /etc/resolv.conf as a symlink to systemd-resolved
      # which may not resolve external names in a DevStack environment.
      # We replace it with a real file using the VM's gateway (OpenStack router
      # running dnsmasq) as the primary nameserver.
      "echo '=== [1/4] Fixing DNS ==='",
      "sudo systemctl stop systemd-resolved 2>/dev/null || true",
      "sudo systemctl disable systemd-resolved 2>/dev/null || true",
      "sudo rm -f /etc/resolv.conf",
      "GATEWAY=$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')",
      "echo \"Gateway / primary DNS: $GATEWAY\"",
      "{ [ -n \"$GATEWAY\" ] && echo \"nameserver $GATEWAY\"; echo 'nameserver 8.8.8.8'; echo 'nameserver 1.1.1.1'; } | sudo tee /etc/resolv.conf",

      # ── Wait for apt lock (unattended-upgrades runs at first boot) ────────
      "echo '=== [2/4] Waiting for apt lock ==='",
      "while sudo fuser /var/lib/apt/lists/lock /var/cache/apt/archives/lock /var/lib/dpkg/lock* >/dev/null 2>&1; do echo 'apt is locked, waiting 5s...'; sleep 5; done",
      "echo 'apt lock released'",

      # ── Install K3s — single-node cluster (control-plane + worker) ────────
      "echo '=== [3/4] Installing K3s ==='",
      "curl -sfL https://get.k3s.io | ${local.k3s_install_cmd}",
      "sudo k3s --version",

      # ── Wait for the node to report Ready ─────────────────────────────────
      "echo '=== [4/4] Waiting for node Ready ==='",
      "until sudo k3s kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 5; done",
      "echo 'K3s node is Ready:'",
      "sudo k3s kubectl get nodes",
    ]
  }

  # Step 2 — download kubeconfig, patch the server addresses, write locally
  provisioner "local-exec" {
    command = <<-SH
      set -e
      FLOATING_IP="${openstack_networking_floatingip_v2.k8s_fip.address}"
      DEVSTACK_HOST_IP="${var.devstack_host_ip}"
      KEY="${path.module}/${var.instance_name}-key.pem"
      CONTEXT_NAME="${var.instance_name}"
      KUBECONFIG_LOCAL="${path.module}/${var.instance_name}-kubeconfig.yaml"
      KUBECONFIG_REMOTE="${path.module}/${var.instance_name}-kubeconfig-remote.yaml"

      # Download the raw kubeconfig (world-readable due to --write-kubeconfig-mode 644)
      ssh -i "$KEY" \
          -o StrictHostKeyChecking=no \
          -o ConnectTimeout=10 \
          ubuntu@"$FLOATING_IP" \
          'cat /etc/rancher/k3s/k3s.yaml' \
        > /tmp/k3s-raw-${var.instance_name}.yaml

      # Variant 1 — server = floating IP (works directly from the DevStack host)
      sed "s|https://127.0.0.1:6443|https://$FLOATING_IP:6443|g" /tmp/k3s-raw-${var.instance_name}.yaml \
        | sed "s/name: default/name: $CONTEXT_NAME/g" \
        | sed "s/cluster: default/cluster: $CONTEXT_NAME/g" \
        | sed "s/user: default/user: $CONTEXT_NAME/g" \
        | sed "s/current-context: default/current-context: $CONTEXT_NAME/g" \
        > "$KUBECONFIG_LOCAL"

      # Variant 2 — server = DevStack host IP (works from the university network via DNAT, see step 3)
      sed "s|https://127.0.0.1:6443|https://$DEVSTACK_HOST_IP:6443|g" /tmp/k3s-raw-${var.instance_name}.yaml \
        | sed "s/name: default/name: $CONTEXT_NAME-remote/g" \
        | sed "s/cluster: default/cluster: $CONTEXT_NAME-remote/g" \
        | sed "s/user: default/user: $CONTEXT_NAME-remote/g" \
        | sed "s/current-context: default/current-context: $CONTEXT_NAME-remote/g" \
        > "$KUBECONFIG_REMOTE"

      rm -f /tmp/k3s-raw-${var.instance_name}.yaml

      # Configure kubectl locally with the floating-IP variant (used on the DevStack host)
      mkdir -p "$HOME/.kube"
      [ -f "$HOME/.kube/config" ] && cp "$HOME/.kube/config" "$HOME/.kube/config.bak"
      cp "$KUBECONFIG_LOCAL" "$HOME/.kube/config"
      chmod 600 "$HOME/.kube/config" "$KUBECONFIG_LOCAL" "$KUBECONFIG_REMOTE"

      echo "Kubeconfig (floating IP) saved to: $KUBECONFIG_LOCAL"
      echo "Kubeconfig (DevStack host IP) saved to: $KUBECONFIG_REMOTE"
      echo "Kubeconfig written to: $HOME/.kube/config"
      echo "Active context: $CONTEXT_NAME"
    SH
  }

  # Step 3 — set up host-level DNAT so the cluster is reachable via the
  # DevStack host's real IP (e.g. 172.17.7.10) from any machine on the
  # university network. The floating IP (172.24.4.x) is only routable from
  # the DevStack host itself. Same pattern as the fullstack-app module.
  provisioner "local-exec" {
    command = <<-SH
      FIP="${openstack_networking_floatingip_v2.k8s_fip.address}"
      HOST_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '/src/{print $7; exit}')
      # Remove any old DNAT rules for this app's ports
      sudo iptables-save | grep -E "DNAT.*(dpt:6443|dpt:80 |dpt:443 |dpts:30000:32767)" | sed 's/^-A/-D/' | while read rule; do sudo iptables -t nat $rule 2>/dev/null; done || true
      # Add fresh rules for the current floating IP
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 6443 -j DNAT --to-destination "$FIP:6443"
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 80 -j DNAT --to-destination "$FIP:80"
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 443 -j DNAT --to-destination "$FIP:443"
      sudo iptables -t nat -A PREROUTING -d "$HOST_IP" -p tcp --dport 30000:32767 -j DNAT --to-destination "$FIP:30000-32767"
      sudo iptables -I FORWARD -d "$FIP" -p tcp -m multiport --dports 6443,80,443 -j ACCEPT
      sudo iptables -I FORWARD -d "$FIP" -p tcp --dport 30000:32767 -j ACCEPT
      echo "DNAT rules set: $HOST_IP -> $FIP (6443, 80, 443, 30000-32767)"
    SH
  }

  triggers = {
    instance_id = openstack_compute_instance_v2.k8s.id
    fip_address = openstack_networking_floatingip_v2.k8s_fip.address
    k3s_version = var.k3s_version
  }
}
