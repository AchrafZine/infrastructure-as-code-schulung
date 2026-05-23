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
  auth_url          = var.auth_url
  user_name         = var.os_username
  password          = var.os_password
  tenant_name       = var.os_project_name
  user_domain_id    = var.os_user_domain_id    # ← added
  project_domain_id = var.os_project_domain_id # ← added
  region            = var.os_region_name       # ← added
  insecure          = true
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
# UBUNTU IMAGE — optional auto-download if image_id is empty.
# Set var.image_id to skip this step (~600MB download).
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

# ┌─────────────────────────────────────────────────────────────┐
# │  INSTANCE 1 — VPN SERVER  (publicly accessible)            │
# │  SSH 22       → open to internet                           │
# │  HTTP 80      → open to internet                           │
# │  UDP vpn_port → open to internet (VPN tunnel endpoint)     │
# │  ICMP         → open (ping)                               │
# └─────────────────────────────────────────────────────────────┘
resource "openstack_networking_secgroup_v2" "vpn_server_sg" {
  name        = "vpn-server-sg"
  description = "VPN server: public SSH, HTTP, VPN tunnel UDP, ICMP"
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
# │  SSH 22   → VPN tunnel (10.10.0.0/24) + private net       │
# │  HTTP 80  → only from VPN tunnel subnet 10.10.0.0/24       │
# │  UDP vpn_port → from OpenStack private net (tunnel UDP)    │
# │  Egress   → allow all (needed for VPN initiation)          │
# └──────────────────────────────────────────────────────────────┘
resource "openstack_networking_secgroup_v2" "vpn_client_sg" {
  name        = "vpn-client-sg"
  description = "VPN client: inbound only from VPN tunnel subnet, full outbound"
}

# SSH from VPN tunnel subnet (jump-host access via tun0)
resource "openstack_networking_secgroup_rule_v2" "client_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "10.10.0.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_client_sg.id
}

# SSH from OpenStack private network (allows server→client maintenance SSH)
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

# Allow inbound UDP VPN tunnel from private network.
# Needed so the server can send tunnel packets to the client even when the
# conntrack state has not yet been established by a client-initiated packet.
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
# SERVER PORT — explicit port so the floating IP is attached
# at creation time (avoids the provider v3 associate API issue).
# ─────────────────────────────────────────────────────────────
resource "openstack_networking_port_v2" "vpn_server_port" {
  name               = "vpn-server-port"
  network_id         = var.private_network_id
  security_group_ids = [openstack_networking_secgroup_v2.vpn_server_sg.id]
}

# SERVER FLOATING IP — stable address, allocated before instances
# so the client can embed it in its service ExecStart at plan time.
resource "openstack_networking_floatingip_v2" "server_fip" {
  pool    = var.floating_ip_pool
  port_id = openstack_networking_port_v2.vpn_server_port.id
}

# CLIENT PORT — no floating IP; only reachable via VPN tunnel.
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
# Also acts as jump host to Instance 2 via the VPN tunnel:
#   ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FIP> ubuntu@10.10.0.2
#
# VPN IMPLEMENTATION:
#   A Python3 UDP TUN tunnel (vpn-server.service) creates tun0
#   at 10.10.0.1/24 and forwards packets to/from Instance 2.
#   No WireGuard or apt-get needed — Python3 is pre-installed
#   on Ubuntu 22.04 cloud images.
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

# Enable IP forwarding (routes VPN traffic between tun0 and ens3)
echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
sysctl -p

# ── Python3 UDP TUN VPN server ────────────────────────────────
# No apt-get required. Uses only Python3 standard library +
# /dev/net/tun (built into the Ubuntu 22.04 kernel).
# Packets read from tun0 are sent via UDP to the first client
# that connects; packets received from UDP are written to tun0.
cat > /usr/local/bin/vpn-server.py <<'PYEOF'
#!/usr/bin/env python3
"""Simple UDP TUN tunnel — server side (lab use, no encryption)."""
import os, socket, struct, select, fcntl, sys

TUNSETIFF = 0x400454ca
IFF_TUN   = 0x0001
IFF_NO_PI = 0x1000

def open_tun(name):
    f = open('/dev/net/tun', 'r+b', buffering=0)
    ifr = struct.pack('16sH14s', name.encode(), IFF_TUN | IFF_NO_PI, b'\x00' * 14)
    fcntl.ioctl(f, TUNSETIFF, ifr)
    return f

def ifup(name, ip, prefix):
    os.system(f'ip addr flush dev {name} 2>/dev/null || true')
    os.system(f'ip addr add {ip}/{prefix} dev {name}')
    os.system(f'ip link set {name} up')

port = int(sys.argv[1])
lip  = sys.argv[2]
pfx  = sys.argv[3]

tun = open_tun('tun0')
ifup('tun0', lip, pfx)

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('', port))
print(f'VPN server: tun0={lip}/{pfx}, UDP port={port}', flush=True)

peer = None
while True:
    r, _, _ = select.select([tun.fileno(), s.fileno()], [], [], 10)
    if tun.fileno() in r:
        pkt = os.read(tun.fileno(), 4096)
        if peer:
            s.sendto(pkt, peer)
    if s.fileno() in r:
        pkt, addr = s.recvfrom(4096)
        peer = addr  # always update — handles client reconnects
        if len(pkt) > 1:
            os.write(tun.fileno(), pkt)
PYEOF
chmod +x /usr/local/bin/vpn-server.py

cat > /etc/systemd/system/vpn-server.service <<'UNIT'
[Unit]
Description=Python3 UDP TUN VPN Server (tun0 = 10.10.0.1)
After=network.target

[Service]
Type=simple
ExecStartPre=-/sbin/ip link delete tun0
ExecStart=/usr/bin/python3 /usr/local/bin/vpn-server.py ${var.vpn_port} 10.10.0.1 24
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now vpn-server.service

# ── Public web server (Python3, zero packages needed) ─────────
mkdir -p /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head><title>VPN Server — Instance 1</title></head>
<body>
  <h1>VPN SERVER — Instance 1 (OpenStack)</h1>
  <p>This web server is publicly accessible from the internet.</p>
  <p>Instance 2 is only reachable via the VPN tunnel (10.10.0.2).</p>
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

# ── Place SSH key so ubuntu user can reach Instance 2 via VPN ─
mkdir -p /home/ubuntu/.ssh
chmod 700 /home/ubuntu/.ssh
cat > /home/ubuntu/.ssh/vpn_key.pem <<'KEYEOF'
${openstack_compute_keypair_v2.vpn_key.private_key}
KEYEOF
chmod 600 /home/ubuntu/.ssh/vpn_key.pem
chown -R ubuntu:ubuntu /home/ubuntu/.ssh

cat >> /home/ubuntu/.ssh/config <<'SSHCONF'

Host 10.10.0.*
    IdentityFile ~/.ssh/vpn_key.pem
    StrictHostKeyChecking no
    User ubuntu
SSHCONF
chmod 600 /home/ubuntu/.ssh/config
chown ubuntu:ubuntu /home/ubuntu/.ssh/config

echo "=== [$(date -u)] SERVER setup done — VPN and web server running ==="
EOF

  metadata = { role = "vpn-server" }
}

# ─────────────────────────────────────────────────────────────
# INSTANCE 2 — VPN CLIENT + PRIVATE WEB SERVER
#
# NO floating IP — not reachable directly from outside.
# Accessible ONLY via the VPN tunnel from Instance 1:
#   ssh ubuntu@10.10.0.2        (from Instance 1 shell)
#   curl http://10.10.0.2       (from Instance 1 shell)
#
# Jump-host access from your machine:
#   ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FIP> ubuntu@10.10.0.2
#
# How the tunnel forms:
#   1. vpn-client.service starts and connects UDP to server floating IP
#   2. Creates tun0 at 10.10.0.2/24 locally
#   3. Server creates tun0 at 10.10.0.1/24 (already running)
#   4. Packets between tun0 interfaces are forwarded via UDP
#
# Security groups are stateful — the client-initiated UDP is
# tracked, so the server's return UDP is automatically allowed.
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

# ── Python3 UDP TUN VPN client ────────────────────────────────
# Connects to server's floating IP on UDP port ${var.vpn_port}.
# Creates tun0 at 10.10.0.2/24 and forwards packets to/from server.
cat > /usr/local/bin/vpn-client.py <<'PYEOF'
#!/usr/bin/env python3
"""Simple UDP TUN tunnel — client side (lab use, no encryption).
Sends a periodic keepalive every 60 s to maintain OpenStack conntrack state,
preventing the UDP session from expiring when the tunnel is idle.
"""
import os, socket, struct, select, fcntl, sys, time

TUNSETIFF   = 0x400454ca
IFF_TUN     = 0x0001
IFF_NO_PI   = 0x1000
KEEPALIVE_S = 60   # send keepalive every 60 s (conntrack UDP timeout ≈ 180 s)

def open_tun(name):
    f = open('/dev/net/tun', 'r+b', buffering=0)
    ifr = struct.pack('16sH14s', name.encode(), IFF_TUN | IFF_NO_PI, b'\x00' * 14)
    fcntl.ioctl(f, TUNSETIFF, ifr)
    return f

def ifup(name, ip, prefix):
    os.system(f'ip addr flush dev {name} 2>/dev/null || true')
    os.system(f'ip addr add {ip}/{prefix} dev {name}')
    os.system(f'ip link set {name} up')

sip  = sys.argv[1]
port = int(sys.argv[2])
lip  = sys.argv[3]
pfx  = sys.argv[4]

tun = open_tun('tun0')
ifup('tun0', lip, pfx)

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.connect((sip, port))
s.send(b'\x00')   # initial keepalive — registers this client with the server
print(f'VPN client: tun0={lip}/{pfx}, server={sip}:{port}, keepalive={KEEPALIVE_S}s', flush=True)

last_ka = time.time()
while True:
    timeout = max(1, KEEPALIVE_S - (time.time() - last_ka))
    r, _, _ = select.select([tun.fileno(), s.fileno()], [], [], timeout)
    # Periodic keepalive to keep OpenStack conntrack alive
    if time.time() - last_ka >= KEEPALIVE_S:
        s.send(b'\x00')
        last_ka = time.time()
    if tun.fileno() in r:
        pkt = os.read(tun.fileno(), 4096)
        s.send(pkt)
    if s.fileno() in r:
        pkt = s.recv(4096)
        if len(pkt) > 1:
            os.write(tun.fileno(), pkt)
PYEOF
chmod +x /usr/local/bin/vpn-client.py

# The server floating IP and VPN port are embedded by OpenTofu at plan time.
cat > /etc/systemd/system/vpn-client.service <<'UNIT'
[Unit]
Description=Python3 UDP TUN VPN Client (tun0 = 10.10.0.2)
After=network.target

[Service]
Type=simple
ExecStartPre=-/sbin/ip link delete tun0
ExecStart=/usr/bin/python3 /usr/local/bin/vpn-client.py ${openstack_networking_floatingip_v2.server_fip.address} ${var.vpn_port} 10.10.0.2 24
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now vpn-client.service

# ── Private web server (Python3, zero packages needed) ────────
mkdir -p /var/www/html
cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html>
<head><title>VPN Client — Instance 2</title></head>
<body>
  <h1>VPN CLIENT — Instance 2 (OpenStack)</h1>
  <p>This web server is <strong>PRIVATE</strong> — reachable ONLY via the VPN tunnel.</p>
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
echo "Waiting for vpn-client.service to establish tun0..."
for i in $(seq 1 60); do
    if ip addr show tun0 2>/dev/null | grep -q '10.10.0.2'; then
        echo "VPN tunnel is up (attempt $i)"
        break
    fi
    echo "Attempt $i/60: tun0 not ready yet, sleeping 5s..."
    sleep 5
done

sleep 3  # brief stabilisation before tests

# ── Self-test ─────────────────────────────────────────────────
{
    echo "=== VPN TEST RESULTS === $(date -u)"
    echo ""
    echo "--- tun0 interface ---"
    ip addr show tun0 2>/dev/null || echo "tun0 not found"
    echo ""
    echo "--- vpn-client.service status ---"
    systemctl status vpn-client.service --no-pager -l | head -20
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
