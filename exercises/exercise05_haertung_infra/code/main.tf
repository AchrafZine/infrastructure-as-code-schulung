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
  region = "us-east-1"
}

# ---------------------------------------------------------------------------
# SSH key pair — automatisch generiert, kein manuelles Erstellen noetig
# ---------------------------------------------------------------------------

# RSA 4096-bit Private Key im Speicher generieren
resource "tls_private_key" "deployer_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Public Key in AWS registrieren
resource "aws_key_pair" "deployer_key" {
  key_name   = "iac-schulung-key"
  public_key = tls_private_key.deployer_key.public_key_openssh

  tags = {
    Name      = "iac-schulung-key"
    ManagedBy = "OpenTofu"
  }
}

# Private Key lokal speichern
resource "local_file" "private_key" {
  content         = tls_private_key.deployer_key.private_key_pem
  filename        = "${path.module}/iac-schulung-key.pem"
  file_permission = "0400"
}

# Aktuellstes Amazon Linux 2023 Image automatisch ermitteln
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# Security Group: Deny All -- Allow Specific
resource "aws_security_group" "hardened_sg" {
  name        = "hardened-security-group"
  description = "Gehaertete Security Group: nur SSH (2222) und HTTPS (443)"

  # SSH auf nicht-standardmaessigem Port erlauben
  ingress {
    description = "SSH auf Port 2222"
    from_port   = 2222
    to_port     = 2222
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # HTTPS erlauben
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Ausgehender Verkehr: alles erlaubt (fuer Updates etc.)
  egress {
    description = "Ausgehender Verkehr erlaubt"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "IaC-Hardened-SG"
  }
}

# Gehaertete EC2-Instanz
resource "aws_instance" "hardened_instance" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t2.micro"
  associate_public_ip_address = true
  key_name                    = aws_key_pair.deployer_key.key_name
  vpc_security_group_ids      = [aws_security_group.hardened_sg.id]

  # Cloud-Init Skript: wird beim ersten Start automatisch als root ausgefuehrt
  user_data = <<-EOF
    #!/bin/bash
    set -e

    # ========== SSH-HAERTUNG ==========
    # Root-Login deaktivieren
    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin no/' \
      /etc/ssh/sshd_config

    # Passwort-Authentifizierung deaktivieren (nur SSH-Key erlaubt)
    sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication no/' \
      /etc/ssh/sshd_config

    # SSH-Port von 22 auf 2222 aendern
    # Alle vorhandenen Port-Zeilen (kommentiert oder nicht) entfernen, dann neu setzen
    sed -i '/^#*Port /d' /etc/ssh/sshd_config
    echo "Port 2222" >> /etc/ssh/sshd_config

    # SELinux erlaubt sshd standardmaessig nur Port 22 (ssh_port_t).
    # Port 2222 muss freigegeben werden, sonst schlaegt der sshd-Restart fehl.
    dnf install -y policycoreutils-python-utils
    semanage port -a -t ssh_port_t -p tcp 2222 2>/dev/null || semanage port -m -t ssh_port_t -p tcp 2222

    # SSH-Dienst neu starten damit Aenderungen wirksam werden
    systemctl restart sshd

    # ========== FIREWALLD (OS-FIREWALL) ==========
    # firewalld ist auf Amazon Linux 2023 vorinstalliert und nativ unterstuetzt
    # UFW ist NICHT in den AL2023-Repositories verfuegbar

    # firewalld installieren (auf neueren AL2023-AMIs nicht mehr vorinstalliert), aktivieren und starten
    dnf install -y firewalld
    systemctl enable firewalld
    systemctl start firewalld

    # Standard-Policy: eingehend blockieren, ausgehend erlauben
    firewall-cmd --set-default-zone=drop

    # Nur notwendige Ports freigeben (permanent = ueberleben Neustart)
    firewall-cmd --permanent --add-port=2222/tcp
    firewall-cmd --permanent --add-port=443/tcp

    # Standard-SSH-Service (Port 22) explizit entfernen
    firewall-cmd --permanent --remove-service=ssh 2>/dev/null || true

    # Regeln aktivieren
    firewall-cmd --reload

    # ========== FAIL2BAN ==========
    # Fail2Ban installieren
    dnf install -y fail2ban

    # Jail-Konfiguration fuer SSH erstellen
    cat > /etc/fail2ban/jail.local <<'JAIL'
    [DEFAULT]
    bantime  = 3600
    findtime = 600
    maxretry = 5

    [sshd]
    enabled  = true
    port     = 2222
    logpath  = /var/log/secure
    maxretry = 5
    JAIL

    # Fail2Ban beim Systemstart aktivieren und sofort starten
    systemctl enable fail2ban
    systemctl start fail2ban

    # ========== AUTOMATISCHE SICHERHEITSUPDATES ==========
    dnf install -y dnf-automatic
    systemctl enable --now dnf-automatic.timer

    # Abschluss-Log schreiben
    echo "Haertung abgeschlossen!" >> /var/log/hardening.log
  EOF

  tags = {
    Name = "IaC-Hardened-Instance"
  }
}

# Oeffentliche IP-Adresse der Instanz ausgeben
output "instance_ip" {
  value       = aws_instance.hardened_instance.public_ip
  description = "Die oeffentliche IP-Adresse der gehaerteten Instanz"
}

# Fertigen SSH-Befehl ausgeben — einfach kopieren und ausfuehren
output "ssh_command" {
  value       = "ssh -p 2222 -i ${local_file.private_key.filename} ec2-user@${aws_instance.hardened_instance.public_ip}"
  description = "SSH-Befehl fuer die Verbindung zur gehaerteten Instanz"
}

output "private_key_path" {
  value       = local_file.private_key.filename
  description = "Pfad zur automatisch generierten Private-Key-Datei"
}
