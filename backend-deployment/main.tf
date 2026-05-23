terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.0"
    }
  }
}

provider "openstack" {
  cloud = "devstack"
}

resource "openstack_compute_keypair_v2" "ssh_key" {
  name       = "webshop-backend-key"
  public_key = file("/home/stud/sshkey.pub")
}

resource "openstack_networking_secgroup_v2" "backend_sg" {
  name        = "backend-sg"
  description = "Erlaubt SSH, ICMP und Backend-Port 3000"
}

resource "openstack_networking_secgroup_rule_v2" "ssh_rule" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.backend_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "backend_rule" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 3000 
  port_range_max    = 3000
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.backend_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "icmp_rule" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.backend_sg.id
}

# VM minimale sans user_data pour éviter les erreurs d'initialisation
resource "openstack_compute_instance_v2" "backend_vm" {
  name            = "webshop-backend-vm"
  image_id        = "c493d030-56c8-4626-9067-895338dab982"
  flavor_name     = "m1.small"
  key_pair        = openstack_compute_keypair_v2.ssh_key.name
  security_groups = [openstack_networking_secgroup_v2.backend_sg.name]

  network {
    name = "private" 
  }
}

# Création et association de la Floating IP
resource "openstack_networking_floatingip_v2" "floating_ip" {
  pool = "public"
}

resource "openstack_networking_floatingip_associate_v2" "fip_assoc" {
  floating_ip = openstack_networking_floatingip_v2.floating_ip.address
  port_id     = openstack_compute_instance_v2.backend_vm.network[0].port
}

output "backend_public_ip" {
  value       = openstack_networking_floatingip_v2.floating_ip.address
  description = "IP publique pour accéder au service"
}