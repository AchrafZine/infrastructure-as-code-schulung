terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# ── Aktuellstes Amazon Linux 2023 Image ──
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# ── Security Group: SSH + ICMP + WireGuard ──
resource "aws_security_group" "vpn_sg" {
  name        = "vpn-security-group"
  description = "Erlaubt SSH, ICMP und WireGuard VPN"

  # SSH
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH Zugang"
  }

  # ICMP (Ping)
  ingress {
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Ping"
  }

  # WireGuard VPN Port
  ingress {
    from_port   = 51820
    to_port     = 51820
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "WireGuard VPN"
  }

  # Ausgehender Traffic erlaubt
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Gesamter ausgehender Traffic"
  }

  tags = {
    Name = "vpn-security-group"
  }
}

# ── Instanz 1: VPN Server ──
resource "aws_instance" "vpn_server" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t2.micro"
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.vpn_sg.id]

  # WireGuard installieren und konfigurieren
  user_data = <<-EOF
    #!/bin/bash
    yum install -y wireguard-tools
    # WireGuard Schluessel generieren
    wg genkey | tee /etc/wireguard/server_private.key | wg pubkey > /etc/wireguard/server_public.key
    # WireGuard Konfiguration erstellen
    cat > /etc/wireguard/wg0.conf <<EOC
    [Interface]
    PrivateKey = $(cat /etc/wireguard/server_private.key)
    Address = 10.200.0.1/24
    ListenPort = 51820
    EOC
    # WireGuard starten
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
  EOF

  tags = {
    Name = "vpn-server"
    Role = "VPN-Server"
  }
}

# ── Instanz 2: VPN Client ──
resource "aws_instance" "vpn_client" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t2.micro"
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.vpn_sg.id]

  # WireGuard installieren
  user_data = <<-EOF
    #!/bin/bash
    yum install -y wireguard-tools
    # WireGuard Schluessel generieren
    wg genkey | tee /etc/wireguard/client_private.key | wg pubkey > /etc/wireguard/client_public.key
    # WireGuard Konfiguration erstellen
    cat > /etc/wireguard/wg0.conf <<EOC
    [Interface]
    PrivateKey = $(cat /etc/wireguard/client_private.key)
    Address = 10.200.0.2/24
    ListenPort = 51820
    EOC
    # WireGuard starten
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
  EOF

  tags = {
    Name = "vpn-client"
    Role = "VPN-Client"
  }
}

# ── Outputs ──
output "vpn_server_public_ip" {
  value       = aws_instance.vpn_server.public_ip
  description = "Öffentliche IP des VPN-Servers"
}

output "vpn_client_public_ip" {
  value       = aws_instance.vpn_client.public_ip
  description = "Öffentliche IP des VPN-Clients"
}

output "vpn_server_private_ip" {
  value       = aws_instance.vpn_server.private_ip
  description = "Private IP des VPN-Servers"
}

output "vpn_client_private_ip" {
  value       = aws_instance.vpn_client.private_ip
  description = "Private IP des VPN-Clients"
}
