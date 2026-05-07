terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = ">= 1.52.0"
    }
  }
}

# Use OpenStack credentials from environment (openrc.sh)
provider "openstack" {}

# Image used for the instances
variable "image_name" {
  default = "cirros-0.6.3-x86_64-disk"
}

# Flavor used for the instances
variable "flavor_name" {
  default = "m1.tiny"
}

# Create a private network
resource "openstack_networking_network_v2" "vpn_lab_network" {
  name = "vpn-lab-network"
}

# Create a subnet inside the private network
resource "openstack_networking_subnet_v2" "vpn_lab_subnet" {
  name       = "vpn-lab-subnet"
  network_id = openstack_networking_network_v2.vpn_lab_network.id
  cidr       = "10.10.10.0/24"
  ip_version = 4
  gateway_ip = "10.10.10.1"
}

# Security group to allow only internal communication
resource "openstack_networking_secgroup_v2" "vpn_only_sg" {
  name        = "vpn-only-security-group"
  description = "Allow only internal communication between instances"
}

# Allow ICMP (ping) only inside private network
resource "openstack_networking_secgroup_rule_v2" "allow_internal_icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "10.10.10.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_only_sg.id
}

# Allow SSH only inside private network
resource "openstack_networking_secgroup_rule_v2" "allow_internal_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "10.10.10.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_only_sg.id
}

# First instance
resource "openstack_compute_instance_v2" "instance_1" {
  name            = "vpn-lab-instance-1"
  image_name      = var.image_name
  flavor_name     = var.flavor_name
  security_groups = [openstack_networking_secgroup_v2.vpn_only_sg.name]

  network {
    uuid        = openstack_networking_network_v2.vpn_lab_network.id
    fixed_ip_v4 = "10.10.10.10"
  }

  # Ensure subnet is fully created before VM
  depends_on = [openstack_networking_subnet_v2.vpn_lab_subnet]
}

# Second instance
resource "openstack_compute_instance_v2" "instance_2" {
  name            = "vpn-lab-instance-2"
  image_name      = var.image_name
  flavor_name     = var.flavor_name
  security_groups = [openstack_networking_secgroup_v2.vpn_only_sg.name]

  network {
    uuid        = openstack_networking_network_v2.vpn_lab_network.id
    fixed_ip_v4 = "10.10.10.11"
  }

  # Ensure subnet is fully created before VM
  depends_on = [openstack_networking_subnet_v2.vpn_lab_subnet]
}

# Outputs
output "instance_1_private_ip" {
  value = "10.10.10.10"
}

output "instance_2_private_ip" {
  value = "10.10.10.11"
}
