terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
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

provider "aws" {
  region = var.aws_region
}

# ---------------------------------------------------------------------------
# SSH key pair — generated automatically, no manual creation required
# ---------------------------------------------------------------------------

# Generate an RSA 4096-bit private key in memory
resource "tls_private_key" "vpn_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the public key in AWS so EC2 can inject it into the instance
resource "aws_key_pair" "vpn_keypair" {
  key_name   = "vpn-lab-key"
  public_key = tls_private_key.vpn_key.public_key_openssh

  tags = {
    Name      = "vpn-lab-key"
    ManagedBy = "OpenTofu"
  }
}

# Save the private key locally so you can SSH into the instance
resource "local_file" "private_key" {
  content         = tls_private_key.vpn_key.private_key_pem
  filename        = "${path.module}/vpn-lab-key.pem"
  file_permission = "0400" # owner read-only (required by SSH)
}

# ─────────────────────────────────────────────────────────────
# Automatically pick the latest Ubuntu 22.04 LTS AMI unless the
# caller overrides var.ami_id.
# ─────────────────────────────────────────────────────────────
data "aws_ami" "ubuntu_2204" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

locals {
  selected_ami = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu_2204.id
}

# ─────────────────────────────────────────────────────────────
# SECURITY GROUPS
# ─────────────────────────────────────────────────────────────

# ┌─────────────────────────────────────────────────────────┐
# │  INSTANCE 1 — VPN SERVER  (publicly accessible)        │
# │  SSH 22    → open to internet                          │
# │  HTTP 80   → open to internet                          │
# │  WireGuard 51820/udp → open to internet               │
# └─────────────────────────────────────────────────────────┘
resource "aws_security_group" "vpn_server_sg" {
  name        = "vpn-server-sg"
  description = "VPN server: public SSH, HTTP, and WireGuard"

  ingress {
    description = "SSH from anywhere"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "WireGuard UDP from anywhere"
    from_port   = var.vpn_port
    to_port     = var.vpn_port
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP from anywhere (public web server)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "ICMP ping from anywhere"
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "vpn-server-sg" }
}

# ┌──────────────────────────────────────────────────────────┐
# │  INSTANCE 2 — VPN CLIENT  (NOT accessible from internet)│
# │  SSH 22   → only from VPN subnet 10.10.0.0/24          │
# │  HTTP 80  → only from VPN subnet 10.10.0.0/24          │
# │  Direct access from internet → TIMEOUT (blocked)       │
# │  Outbound → fully open (needed for bootstrap)          │
# └──────────────────────────────────────────────────────────┘
resource "aws_security_group" "vpn_client_sg" {
  name        = "vpn-client-sg"
  description = "VPN client: inbound only from VPN tunnel, full outbound"

  ingress {
    description = "SSH only via VPN tunnel"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["10.10.0.0/24"]
  }

  ingress {
    description = "HTTP only via VPN tunnel"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["10.10.0.0/24"]
  }

  # Full outbound — needed for bootstrap (apt-get, SSH key exchange)
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "vpn-client-sg" }
}

# ─────────────────────────────────────────────────────────────
# SERVER EIP — stable public IP, allocated before the instance
# so it can be embedded in the client's user_data at plan time.
# ─────────────────────────────────────────────────────────────
resource "aws_eip" "vpn_server_ip" {
  domain = "vpc"
  tags   = { Name = "vpn-server-eip" }
}

resource "aws_eip_association" "vpn_server_assoc" {
  instance_id   = aws_instance.vpn_server.id
  allocation_id = aws_eip.vpn_server_ip.id
}

# ─────────────────────────────────────────────────────────────
# INSTANCE 1 — VPN SERVER + PUBLIC WEB SERVER
#
# Directly reachable from the internet:
#   ssh -i ./vpn-lab-key.pem ubuntu@<SERVER_PUBLIC_IP>
#   curl http://<SERVER_PUBLIC_IP>
#
# Also acts as jump host and VPN gateway to Instance 2.
# The SSH key is placed on the server so you can then do:
#   ssh ubuntu@10.10.0.2   (from within the server shell)
# ─────────────────────────────────────────────────────────────
resource "aws_instance" "vpn_server" {
  ami                    = local.selected_ami
  instance_type          = var.instance_type
  key_name               = aws_key_pair.vpn_keypair.key_name
  vpc_security_group_ids = [aws_security_group.vpn_server_sg.id]

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1
VPN_PORT="${var.vpn_port}"

echo "=== [$(date -u)] SERVER setup starting ==="

# Enable IP forwarding for VPN routing
echo 'net.ipv4.ip_forward=1' >> /etc/sysctl.conf
sysctl -p

apt-get update -y
apt-get install -y wireguard apache2

# ── Public web server (reachable from internet directly) ──
systemctl enable --now apache2
cat > /var/www/html/index.html <<'HTML'
<h1>VPN SERVER — Instance 1</h1>
<p>This web server is publicly accessible from the internet.</p>
HTML

# ── Place the SSH key so the ubuntu user can reach Instance 2 ──
# Once on the server, run: ssh ubuntu@10.10.0.2
mkdir -p /home/ubuntu/.ssh
chmod 700 /home/ubuntu/.ssh
cat > /home/ubuntu/.ssh/vpn_key.pem <<'KEYEOF'
${tls_private_key.vpn_key.private_key_pem}
KEYEOF
chmod 600 /home/ubuntu/.ssh/vpn_key.pem
chown -R ubuntu:ubuntu /home/ubuntu/.ssh

# ── Configure SSH client on server to use the key for 10.10.0.x ──
cat >> /home/ubuntu/.ssh/config <<'SSHCONF'

Host 10.10.0.*
    IdentityFile ~/.ssh/vpn_key.pem
    StrictHostKeyChecking no
    User ubuntu
SSHCONF
chmod 600 /home/ubuntu/.ssh/config
chown ubuntu:ubuntu /home/ubuntu/.ssh/config

# ── WireGuard server setup ──
mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
SERVER_PRIV=$(wg genkey)
SERVER_PUB=$(echo "$SERVER_PRIV" | wg pubkey)

# Store public key where the client can fetch it via SSH
mkdir -p /home/ubuntu/wireguard
echo "$SERVER_PUB" > /home/ubuntu/wireguard/server_pub.txt
chown -R ubuntu:ubuntu /home/ubuntu/wireguard
chmod 644 /home/ubuntu/wireguard/server_pub.txt

cat > /etc/wireguard/wg0.conf <<WGEOF
[Interface]
Address = 10.10.0.1/24
PrivateKey = $SERVER_PRIV
ListenPort = $VPN_PORT
PostUp   = iptables -A FORWARD -i wg0 -j ACCEPT; iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT; iptables -t nat -D POSTROUTING -o eth0 -j MASQUERADE
WGEOF
chmod 600 /etc/wireguard/wg0.conf

wg-quick up wg0
systemctl enable wg-quick@wg0
echo "WireGuard interface up. Waiting for client public key..."

CLIENT_PUB_FILE=/home/ubuntu/wireguard/client_pub.txt

# Poll for client public key (up to 6 minutes)
for i in $(seq 1 72); do
  if [[ -s "$CLIENT_PUB_FILE" ]]; then
    CLIENT_PUB=$(cat "$CLIENT_PUB_FILE")
    echo "Got client public key: $CLIENT_PUB"

    # Register the client peer live — no restart required
    wg set wg0 peer "$CLIENT_PUB" allowed-ips 10.10.0.2/32

    # Persist so the peer survives reboots
    cat >> /etc/wireguard/wg0.conf <<PEEREOF

[Peer]
PublicKey = $CLIENT_PUB
AllowedIPs = 10.10.0.2/32
PEEREOF

    echo "Peer added. Server fully operational."
    exit 0
  fi
  echo "Attempt $i/72: client key not present yet, sleeping 5s..."
  sleep 5
done

echo "WARNING: timed out waiting for client key. Peer NOT added."
EOF

  tags = { Name = "vpn-server" }
}

# ─────────────────────────────────────────────────────────────
# INSTANCE 2 — VPN CLIENT + PRIVATE WEB SERVER
#
# NOT reachable from the internet (SG blocks all public inbound).
#
# Accessible ONLY via the VPN tunnel from Instance 1:
#   ssh ubuntu@10.10.0.2       (from Instance 1 shell)
#   curl http://10.10.0.2      (from Instance 1 shell)
#
# Bootstrap: uses its default-VPC auto-assigned public IP to
# run apt-get and do SSH key exchange with the server. After
# bootstrap this temporary IP is useless because the SG blocks
# all inbound from the internet — only 10.10.0.0/24 is allowed.
#
# NO Elastic IP is allocated for this instance.
# ─────────────────────────────────────────────────────────────
resource "aws_instance" "vpn_client" {
  depends_on = [aws_instance.vpn_server, aws_eip_association.vpn_server_assoc]

  ami                    = local.selected_ami
  instance_type          = var.instance_type
  key_name               = aws_key_pair.vpn_keypair.key_name
  vpc_security_group_ids = [aws_security_group.vpn_client_sg.id]

  # Temporary public IP for bootstrap outbound traffic only.
  # The SG blocks all inbound, so this IP is unreachable from outside.
  associate_public_ip_address = true

  user_data = <<-EOF
#!/bin/bash
set -euo pipefail
exec > /var/log/userdata.log 2>&1
SERVER_IP="${aws_eip.vpn_server_ip.public_ip}"
VPN_PORT="${var.vpn_port}"

echo "=== [$(date -u)] CLIENT setup starting ==="

apt-get update -y
apt-get install -y wireguard openssh-client apache2

# ── Private web server — only reachable via VPN tunnel ────
systemctl enable --now apache2
cat > /var/www/html/index.html <<'HTML'
<h1>VPN CLIENT — Instance 2</h1>
<p>This web server is PRIVATE — reachable ONLY via the VPN tunnel.</p>
<p>You cannot access this page directly from the internet.</p>
HTML

# ── Embed the SSH private key for key exchange with server ──
mkdir -p /root/.ssh
chmod 700 /root/.ssh
cat > /root/.ssh/vpn_key.pem <<'KEYEOF'
${tls_private_key.vpn_key.private_key_pem}
KEYEOF
chmod 600 /root/.ssh/vpn_key.pem

SSH_CMD="ssh -i /root/.ssh/vpn_key.pem \
             -o StrictHostKeyChecking=no \
             -o ConnectTimeout=10 \
             -o BatchMode=yes"

# ── Step 1: Fetch server WireGuard public key ─────────────
echo "Waiting for server to be reachable and have its WG key..."
SERVER_PUB=""
for i in $(seq 1 72); do
  SERVER_PUB=$($SSH_CMD ubuntu@$SERVER_IP \
    "cat /home/ubuntu/wireguard/server_pub.txt" 2>/dev/null || true)
  if [[ -n "$SERVER_PUB" ]]; then
    echo "Got server public key: $SERVER_PUB"
    break
  fi
  echo "Attempt $i/72: server not ready, sleeping 5s..."
  sleep 5
done

if [[ -z "$SERVER_PUB" ]]; then
  echo "ERROR: could not retrieve server public key. Aborting."
  exit 1
fi

# ── Step 2: Generate client WireGuard keys ────────────────
mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
CLIENT_PRIV=$(wg genkey)
CLIENT_PUB=$(echo "$CLIENT_PRIV" | wg pubkey)
echo "Client public key: $CLIENT_PUB"

# ── Step 3: Push client public key to server ─────────────
$SSH_CMD ubuntu@$SERVER_IP \
  "mkdir -p /home/ubuntu/wireguard && \
   echo '$CLIENT_PUB' | sudo tee /home/ubuntu/wireguard/client_pub.txt > /dev/null"
echo "Client public key pushed to server."

# ── Step 4: Build wg0.conf and bring tunnel up ───────────
cat > /etc/wireguard/wg0.conf <<WGEOF
[Interface]
Address = 10.10.0.2/24
PrivateKey = $CLIENT_PRIV

[Peer]
PublicKey = $SERVER_PUB
Endpoint = $SERVER_IP:$VPN_PORT
AllowedIPs = 10.10.0.1/32
PersistentKeepalive = 25
WGEOF
chmod 600 /etc/wireguard/wg0.conf

echo "Waiting 20s for server to register peer..."
sleep 20

wg-quick up wg0
systemctl enable wg-quick@wg0

echo "Waiting 15s for WireGuard handshake..."
sleep 15

# ── Step 5: Self-test ─────────────────────────────────────
{
  echo "=== VPN TEST RESULTS === $(date -u)"
  echo ""
  echo "--- WireGuard status ---"
  wg show
  echo ""
  echo "--- Ping server tunnel IP (10.10.0.1) ---"
  ping -c 4 10.10.0.1 && echo "PING OK" || echo "PING FAILED"
  echo ""
  echo "--- HTTP to server via VPN ---"
  curl -s --connect-timeout 5 http://10.10.0.1 \
    && echo "" && echo "HTTP SERVER OK" || echo "HTTP SERVER FAILED"
  echo ""
  echo "--- HTTP to this instance (localhost check) ---"
  curl -s --connect-timeout 5 http://127.0.0.1 \
    && echo "" && echo "HTTP CLIENT LOCAL OK" || echo "HTTP CLIENT LOCAL FAILED"
  echo ""
} | tee /home/ubuntu/vpn_test.txt

chown ubuntu:ubuntu /home/ubuntu/vpn_test.txt
echo "=== [$(date -u)] CLIENT setup done ==="
EOF

  tags = { Name = "vpn-client" }
}