terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 1.54"
    }
  }
}

provider "openstack" {
  user_name   = "admin"
  tenant_name = "admin"
  password    = "123456789"
  auth_url    = "http://143.93.181.170/identity/v3"
  region      = "RegionOne"
}

# ── Security Group: SSH + ICMP + WireGuard ──
resource "openstack_networking_secgroup_v2" "vpn_sg" {
  name        = "vpn-security-group"
  description = "Erlaubt SSH, ICMP und WireGuard VPN"
}

# SSH Regel
resource "openstack_networking_secgroup_rule_v2" "ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_sg.id
  description       = "SSH Zugang"
}

# ICMP Regel (Ping)
resource "openstack_networking_secgroup_rule_v2" "icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_sg.id
  description       = "Ping"
}

# WireGuard VPN Regel
resource "openstack_networking_secgroup_rule_v2" "wireguard" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "udp"
  port_range_min    = 51820
  port_range_max    = 51820
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.vpn_sg.id
  description       = "WireGuard VPN"
}

# ── Instanz 1: VPN Server ──
resource "openstack_compute_instance_v2" "vpn_server" {
  name            = "vpn-server"
  image_id        = "a7029346-5934-4355-ac48-5e9774896c9a"
  flavor_id       = "1"
  security_groups = [openstack_networking_secgroup_v2.vpn_sg.name]

  network {
    name = "private"
  }

  user_data = <<-EOF
    #!/bin/bash
    # WireGuard installieren
    apt-get update && apt-get install -y wireguard
    # Schluessel generieren
    wg genkey | tee /etc/wireguard/server_private.key | wg pubkey > /etc/wireguard/server_public.key
    # Konfiguration erstellen
    cat > /etc/wireguard/wg0.conf <<EOC
    [Interface]
    PrivateKey = $(cat /etc/wireguard/server_private.key)
    Address = 10.200.0.1/24
    ListenPort = 51820
    EOC
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
  EOF

  metadata = {
    Role = "VPN-Server"
  }
}

# ── Instanz 2: VPN Client ──
resource "openstack_compute_instance_v2" "vpn_client" {
  name            = "vpn-client"
  image_id        = "a7029346-5934-4355-ac48-5e9774896c9a"
  flavor_id       = "1"
  security_groups = [openstack_networking_secgroup_v2.vpn_sg.name]

  network {
    name = "private"
  }

  user_data = <<-EOF
    #!/bin/bash
    # WireGuard installieren
    apt-get update && apt-get install -y wireguard
    # Schluessel generieren
    wg genkey | tee /etc/wireguard/client_private.key | wg pubkey > /etc/wireguard/client_public.key
    # Konfiguration erstellen
    cat > /etc/wireguard/wg0.conf <<EOC
    [Interface]
    PrivateKey = $(cat /etc/wireguard/client_private.key)
    Address = 10.200.0.2/24
    ListenPort = 51820
    EOC
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
  EOF

  metadata = {
    Role = "VPN-Client"
  }
}

# ── Outputs ──
output "vpn_server_ip" {
  value       = openstack_compute_instance_v2.vpn_server.access_ip_v4
  description = "IP des VPN-Servers"
}

output "vpn_client_ip" {
  value       = openstack_compute_instance_v2.vpn_client.access_ip_v4
  description = "IP des VPN-Clients"
}
