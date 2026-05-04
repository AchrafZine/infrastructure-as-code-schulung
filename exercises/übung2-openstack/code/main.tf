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
  auth_url    = "http://IP-DES-SERVERS/identity/v3"
  region      = "RegionOne"
}

# OpenStack Instanz erstellen
resource "openstack_compute_instance_v2" "demo_instance" {
  name            = "OpenTofu-Minimal-Demo"
  image_id        = "DEINE-IMAGE-ID-HIER"  # openstack image list
  flavor_id       = "1"                     # m1.tiny
  security_groups = ["default"]

  network {
    name = "private"
  }
}

# IP-Adresse der Instanz ausgeben
output "instance_ip" {
  value       = openstack_compute_instance_v2.demo_instance.access_ip_v4
  description = "Die IP-Adresse der OpenStack-Instanz"
}
