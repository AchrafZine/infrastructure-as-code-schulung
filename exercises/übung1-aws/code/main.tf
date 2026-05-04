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

# Aktuellstes Amazon Linux 2023 Image automatisch ermitteln
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# EC2-Instanz erstellen
resource "aws_instance" "demo_instance" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t2.micro"
  associate_public_ip_address = true

  tags = {
    Name = "OpenTofu-Minimal-Demo"
  }
}

# Öffentliche IP-Adresse ausgeben
output "instance_ip" {
  value       = aws_instance.demo_instance.public_ip
  description = "Die öffentliche IP-Adresse der EC2-Instanz"
}
