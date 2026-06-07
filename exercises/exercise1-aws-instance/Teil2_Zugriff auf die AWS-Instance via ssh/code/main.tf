# Terraform Grundkonfiguration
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

# AWS Provider (Region festlegen)
provider "aws" {
  # Region, in der alle Ressourcen erstellt werden
  region = "us-east-1" 
}

# ---------------------------------------------------------------------------
# SSH key pair — automatisch generiert, kein manuelles Erstellen nötig
# ---------------------------------------------------------------------------

# RSA 4096-bit Private Key im Speicher generieren
resource "tls_private_key" "sshconnect_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Public Key in AWS registrieren, damit EC2 ihn der Instanz hinzufügt
resource "aws_key_pair" "sshconnect" {
  key_name   = "sshconnect-key"
  public_key = tls_private_key.sshconnect_key.public_key_openssh

  tags = {
    Name      = "sshconnect-key"
    ManagedBy = "OpenTofu"
  }
}

# Private Key lokal speichern, damit SSH-Verbindung möglich ist
resource "local_file" "private_key" {
  content         = tls_private_key.sshconnect_key.private_key_pem
  filename        = "${path.module}/sshconnect-key.pem"
  file_permission = "0400" # nur lesbar durch Besitzer (von SSH verlangt)
}

# 1. Dynamische Auswahl eines Ubuntu AMIs
data "aws_ami" "ubuntu" {
  most_recent = true

  # Offizieller Ubuntu Publisher (Canonical)
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# 2. Security Group (Firewall Regeln)
resource "aws_security_group" "allow_sshconnect" {
  name        = "allow_sshconnect"
  description = "Allow SSH inbound traffic"

  # Eingehender SSH Traffic (Port 22)
  ingress {
    description = "SSH from VPC"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"

    # Sicherheitsrisiko:
    # Zugriff von allen IP-Adressen erlaubt
    # Besser: eigene IP verwenden (z.B. "X.X.X.X/32")
    cidr_blocks = ["0.0.0.0/0"] # Besser: auf eigene IP beschränken
  }

  # Eingehender HTTP Traffic (Port 80)
  ingress {
    description = "HTTP access"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Ausgehender Traffic (alles erlaubt)
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# 3. EC2 Instanz erstellen
resource "aws_instance" "ssh-server" {

  # Verwendet das dynamisch gefundene Ubuntu AMI
  ami           = data.aws_ami.ubuntu.id

  # Instanz-Typ (kostenlos im Free Tier)
  instance_type = "t2.micro"

  # SSH Zugriff konfigurieren — automatisch generierter Schlüssel
  key_name      = aws_key_pair.sshconnect.key_name 

  # Security Group zuweisen
  vpc_security_group_ids = [aws_security_group.allow_sshconnect.id]
  associate_public_ip_address = true

  # Automatisches Setup beim Start (User Data)
  user_data = <<-EOF
            #!/bin/bash
            apt update -y
            apt install -y nginx

            systemctl start nginx
            systemctl enable nginx

            cat <<'HTML' > /var/www/html/index.html
            <html>
            <head><title>Hello</title></head>
            <body>
                <h1>Hello World from OpenTofu &#128640;</h1>
                <p>Deployed automatically with &#10084;</p>
            </body>
            </html>
            HTML
            EOF

  tags = {
    Name = "OpenTofu-SSH-Instance"
  }
}

output "instance_public_ip" {
  # Gibt die Public IP der EC2 Instanz aus
  value = aws_instance.ssh-server.public_ip
}

output "ssh_command" {
  description = "SSH command to connect to the instance using auto-generated key"
  value       = "ssh -i ${local_file.private_key.filename} ubuntu@${aws_instance.ssh-server.public_ip}"
}

output "private_key_path" {
  description = "Path to the auto-generated private key file"
  value       = local_file.private_key.filename
}