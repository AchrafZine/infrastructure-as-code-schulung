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
  # domain_name intentionally omitted — DevStack exports OS_USER_DOMAIN_ID and
  # OS_PROJECT_DOMAIN_ID via openrc which the provider picks up automatically.
  insecure = true
}

# ─────────────────────────────────────────────────────────────
# SSH KEY PAIR — auto-generated, private key saved locally.
# No pre-existing .pem file required.
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_keypair_v2" "vpn_key" {
  name = var.key_pair_name
}

resource "local_sensitive_file" "vpn_private_key" {
  content         = openstack_compute_keypair_v2.vpn_key.private_key
  filename        = "${path.module}/${var.key_pair_name}.pem"
  file_permission = "0600"
}

# ─────────────────────────────────────────────────────────────
# UBUNTU IMAGE — reuse existing Glance image via var.image_id.
# Set var.image_id to "" to auto-download (~600MB).
# ─────────────────────────────────────────────────────────────
resource "openstack_images_image_v2" "ubuntu_2204" {
  count = var.image_id == "" ? 1 : 0

  name             = "ubuntu-22.04-cloud"
  image_source_url = "https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
  container_format = "bare"
  disk_format      = "qcow2"
  image_cache_path = "/tmp"
  visibility       = "private"
}

locals {
  ubuntu_image_id = var.image_id != "" ? var.image_id : openstack_images_image_v2.ubuntu_2204[0].id
}

# ─────────────────────────────────────────────────────────────
# SECURITY GROUPS
# ─────────────────────────────────────────────────────────────

# ┌──────────────────────────────────────────────────────────────┐
# │  INSTANCE 1 — VPN SERVER  (publicly accessible)             │
# │  SSH 22          → open to internet                         │
# │  HTTP 80         → open to internet                         │
# │  UDP vpn_port    → open to internet (WireGuard endpoint)    │
# │  ICMP            → open (ping)                              │
# └──────────────────────────────────────────────────────────────┘
resource "openstack_networking_secgroup_v2" "vpn_server_sg" {
  name        = "vpn-server-sg"
  description = "VPN server: public SSH, HTTP, WireGuard UDP, ICMP"
}

resource "openstack_networking_secgroup_rule_v2" "server_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_server_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "server_http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_server_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "server_vpn_udp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "udp"
  port_range_min    = var.vpn_port
  port_range_max    = var.vpn_port
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_server_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "server_icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_server_sg.id
}

# ┌──────────────────────────────────────────────────────────────┐
# │  INSTANCE 2 — VPN CLIENT  (NOT accessible from internet)    │
# │  SSH 22       → VPN tunnel (10.10.0.0/24) only             │
# │  HTTP 80      → VPN tunnel (10.10.0.0/24) only             │
# │  UDP vpn_port → from OpenStack private net (tunnel UDP)     │
# │  Egress       → allow all (needed for VPN initiation)       │
# └──────────────────────────────────────────────────────────────┘
resource "openstack_networking_secgroup_v2" "vpn_client_sg" {
  name        = "vpn-client-sg"
  description = "VPN client: inbound only from VPN tunnel subnet, full outbound"
}

resource "openstack_networking_secgroup_rule_v2" "client_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "10.10.0.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_client_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "client_ssh_private" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "10.0.0.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_client_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "client_http" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "10.10.0.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_client_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "client_vpn_udp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "udp"
  port_range_min    = var.vpn_port
  port_range_max    = var.vpn_port
  remote_ip_prefix  = "10.0.0.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_client_sg.id
}

# ─────────────────────────────────────────────────────────────
# NETWORK PORTS & FLOATING IP
# ─────────────────────────────────────────────────────────────

# SERVER PORT — explicit port so the floating IP is attached at creation time.
resource "openstack_networking_port_v2" "vpn_server_port" {
  name               = "vpn-server-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.vpn_server_sg.id]
}

# SERVER FLOATING IP — stable address allocated before instances boot
# so the client can embed it in its WireGuard config at plan time.
resource "openstack_networking_floatingip_v2" "server_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.vpn_server_port.id
}

# CLIENT PORT — no floating IP; only reachable via WireGuard tunnel.
resource "openstack_networking_port_v2" "vpn_client_port" {
  name               = "vpn-client-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.vpn_client_sg.id]
}

# ─────────────────────────────────────────────────────────────
# INSTANCE 1 — VPN SERVER + PUBLIC WEB SERVER
#
# Reachable from the host machine:
#   ssh -i vpn-lab-key.pem ubuntu@<SERVER_FLOATING_IP>
#   curl http://<SERVER_FLOATING_IP>
#
# VPN IMPLEMENTATION: WireGuard (wg0 = 10.10.0.1/24)
#   - Generates server keypair at runtime with `wg genkey`
#   - Waits for client public key via SSH (retries up to 6 min)
#   - Starts wg-quick after key exchange
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_instance_v2" "vpn_server" {
  name        = "vpn-server"
  image_id    = local.ubuntu_image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.vpn_key.name

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.vpn_server_port.id
  }

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1

echo "=== [$(date -u)] SERVER setup starting ==="

# Silence sudo hostname warning
echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Fix DNS before any apt-get calls
echo "nameserver 8.8.8.8" > /etc/resolv.conf

# Enable IP forwarding (routes VPN traffic between wg0 and ens3)
echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
sysctl -p

# ── Install WireGuard ─────────────────────────────────────────
apt-get update -y
apt-get install -y wireguard-tools

# ── Generate server WireGuard keypair ────────────────────────
mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
wg genkey | tee /etc/wireguard/server_private.key | wg pubkey > /etc/wireguard/server_public.key
chmod 600 /etc/wireguard/server_private.key

SERVER_PRIVATE=$(cat /etc/wireguard/server_private.key)
SERVER_PUBLIC=$(cat /etc/wireguard/server_public.key)

echo "Server public key: $SERVER_PUBLIC"

# ── Place SSH key so the server can reach the client ─────────
mkdir -p /home/ubuntu/.ssh
chmod 700 /home/ubuntu/.ssh
cat > /home/ubuntu/.ssh/vpn_key.pem <<'KEYEOF'
${openstack_compute_keypair_v2.vpn_key.private_key}
KEYEOF
chmod 600 /home/ubuntu/.ssh/vpn_key.pem
chown -R ubuntu:ubuntu /home/ubuntu/.ssh

cat >> /home/ubuntu/.ssh/config <<'SSHCONF'

Host 10.0.0.*
    IdentityFile ~/.ssh/vpn_key.pem
    StrictHostKeyChecking no
    User ubuntu
SSHCONF
chmod 600 /home/ubuntu/.ssh/config
chown ubuntu:ubuntu /home/ubuntu/.ssh/config

# ── Wait for client to be reachable and fetch its public key ─
echo "Waiting for vpn-client to be reachable..."
CLIENT_PUBLIC=""
for i in $(seq 1 72); do
    CLIENT_IP=$(ssh -i /home/ubuntu/.ssh/vpn_key.pem \
        -o StrictHostKeyChecking=no \
        -o ConnectTimeout=5 \
        ubuntu@vpn-client \
        'cat /etc/wireguard/client_public.key 2>/dev/null' 2>/dev/null || true)
    if [ -n "$CLIENT_IP" ]; then
        CLIENT_PUBLIC="$CLIENT_IP"
        echo "Got client public key: $CLIENT_PUBLIC (attempt $i)"
        break
    fi
    echo "Attempt $i/72: client not ready yet, sleeping 5s..."
    sleep 5
done

if [ -z "$CLIENT_PUBLIC" ]; then
    echo "ERROR: Could not fetch client public key after 6 minutes"
    exit 1
fi

# ── Write WireGuard server config ────────────────────────────
cat > /etc/wireguard/wg0.conf <<WGCONF
[Interface]
Address = 10.10.0.1/24
ListenPort = ${var.vpn_port}
PrivateKey = $SERVER_PRIVATE

[Peer]
PublicKey = $CLIENT_PUBLIC
AllowedIPs = 10.10.0.2/32
WGCONF
chmod 600 /etc/wireguard/wg0.conf

wg-quick up wg0
systemctl enable wg-quick@wg0

echo "WireGuard server up — wg0 = 10.10.0.1/24"

# ── Public web server (Python3, zero packages needed) ────────
mkdir -p /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head><title>VPN Server — Instance 1</title></head>
<body>
  <h1>VPN SERVER — Instance 1 (OpenStack)</h1>
  <p>This web server is publicly accessible from the internet.</p>
  <p>Instance 2 is only reachable via the WireGuard VPN tunnel (10.10.0.2).</p>
</body>
</html>
HTML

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

echo "=== [$(date -u)] SERVER setup done — WireGuard and web server running ==="
EOF

  metadata = { role = "vpn-server" }
}

# ─────────────────────────────────────────────────────────────
# INSTANCE 2 — VPN CLIENT + PRIVATE WEB SERVER
#
# NO floating IP — not reachable directly from outside.
# Accessible ONLY via the WireGuard tunnel from Instance 1:
#   ssh ubuntu@10.10.0.2        (from Instance 1 shell)
#   curl http://10.10.0.2       (from Instance 1 shell)
#
# Jump-host access from your machine:
#   ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FIP> ubuntu@10.10.0.2
#
# How the tunnel forms:
#   1. Client generates its WireGuard keypair and writes public key to disk
#   2. Server polls the client via SSH until it can read the public key
#   3. Server writes wg0.conf with client's public key and runs wg-quick up
#   4. Client polls the server for its public key, then brings up wg0
# ─────────────────────────────────────────────────────────────
resource "openstack_compute_instance_v2" "vpn_client" {
  depends_on = [
    openstack_compute_instance_v2.vpn_server,
    openstack_networking_floatingip_v2.server_fip
  ]

  name        = "vpn-client"
  image_id    = local.ubuntu_image_id
  flavor_name = var.flavor_name
  key_pair    = openstack_compute_keypair_v2.vpn_key.name

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  network {
    port = openstack_networking_port_v2.vpn_client_port.id
  }

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1

echo "=== [$(date -u)] CLIENT setup starting ==="

# Silence sudo hostname warning
echo "127.0.1.1 $(hostname)" >> /etc/hosts

# Fix DNS before any apt-get calls
echo "nameserver 8.8.8.8" > /etc/resolv.conf

# ── Install WireGuard ─────────────────────────────────────────
apt-get update -y
apt-get install -y wireguard-tools

# ── Generate client WireGuard keypair ────────────────────────
mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
wg genkey | tee /etc/wireguard/client_private.key | wg pubkey > /etc/wireguard/client_public.key
chmod 600 /etc/wireguard/client_private.key

CLIENT_PRIVATE=$(cat /etc/wireguard/client_private.key)
CLIENT_PUBLIC=$(cat /etc/wireguard/client_public.key)

echo "Client public key: $CLIENT_PUBLIC"
echo "Client public key is ready for server to fetch."

# ── Wait for server to publish its public key ────────────────
echo "Waiting for WireGuard server to be ready..."
SERVER_PUBLIC=""
for i in $(seq 1 72); do
    KEY=$(ssh -o StrictHostKeyChecking=no \
              -o ConnectTimeout=5 \
              -i /etc/wireguard/../home/ubuntu/.ssh/authorized_keys \
              ubuntu@${openstack_networking_floatingip_v2.server_fip.address} \
              'cat /etc/wireguard/server_public.key 2>/dev/null' 2>/dev/null || true)
    if [ -n "$KEY" ]; then
        SERVER_PUBLIC="$KEY"
        echo "Got server public key: $SERVER_PUBLIC (attempt $i)"
        break
    fi
    echo "Attempt $i/72: server not ready yet, sleeping 5s..."
    sleep 5
done

if [ -z "$SERVER_PUBLIC" ]; then
    echo "ERROR: Could not fetch server public key after 6 minutes"
    exit 1
fi

# ── Write WireGuard client config ────────────────────────────
cat > /etc/wireguard/wg0.conf <<WGCONF
[Interface]
Address = 10.10.0.2/24
PrivateKey = $CLIENT_PRIVATE

[Peer]
PublicKey = $SERVER_PUBLIC
Endpoint = ${openstack_networking_floatingip_v2.server_fip.address}:${var.vpn_port}
AllowedIPs = 10.10.0.1/32
PersistentKeepalive = 25
WGCONF
chmod 600 /etc/wireguard/wg0.conf

wg-quick up wg0
systemctl enable wg-quick@wg0

echo "WireGuard client up — wg0 = 10.10.0.2/24"

# ── Private web server (Python3, zero packages needed) ───────
mkdir -p /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head><title>VPN Client — Instance 2</title></head>
<body>
  <h1>VPN CLIENT — Instance 2 (OpenStack)</h1>
  <p>This web server is <strong>PRIVATE</strong> — reachable ONLY via the WireGuard VPN tunnel.</p>
  <p>You cannot access this page directly from the internet.</p>
</body>
</html>
HTML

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

# ── Wait for VPN tunnel to come up ────────────────────────────
echo "Waiting for wg0 to be established..."
for i in $(seq 1 60); do
    if ip addr show wg0 2>/dev/null | grep -q '10.10.0.2'; then
        echo "WireGuard tunnel is up (attempt $i)"
        break
    fi
    echo "Attempt $i/60: wg0 not ready yet, sleeping 5s..."
    sleep 5
done

sleep 3  # brief stabilisation before tests

# ── Self-test ─────────────────────────────────────────────────
{
    echo "=== VPN TEST RESULTS === $(date -u)"
    echo ""
    echo "--- wg0 interface ---"
    ip addr show wg0 2>/dev/null || echo "wg0 not found"
    echo ""
    echo "--- WireGuard status ---"
    wg show 2>/dev/null || echo "wg show failed"
    echo ""
    echo "--- Ping server VPN IP (10.10.0.1) ---"
    ping -c 4 10.10.0.1 && echo "PING OK" || echo "PING FAILED"
    echo ""
    echo "--- HTTP to server via VPN (10.10.0.1:80) ---"
    curl -s --connect-timeout 5 http://10.10.0.1 \
        && echo "" && echo "HTTP SERVER OK" || echo "HTTP SERVER FAILED"
    echo ""
    echo "--- HTTP to this instance localhost ---"
    curl -s --connect-timeout 5 http://127.0.0.1 \
        && echo "" && echo "HTTP CLIENT LOCAL OK" || echo "HTTP CLIENT LOCAL FAILED"
    echo ""
} | tee /home/ubuntu/vpn_test.txt

chown ubuntu:ubuntu /home/ubuntu/vpn_test.txt
echo "=== [$(date -u)] CLIENT setup done ==="
EOF

  metadata = { role = "vpn-client" }
}
