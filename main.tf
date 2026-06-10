terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = ">= 1.52.0"
    }
  }
}

provider "openstack" {}

resource "openstack_networking_network_v2" "vpn_lab_network" {
  name           = "vpn-lab-network"
  admin_state_up = true
}

resource "openstack_networking_subnet_v2" "vpn_lab_subnet" {
  network_id = openstack_networking_network_v2.vpn_lab_network.id
  cidr       = "172.17.7.0/24"
  ip_version = 4
}

resource "openstack_networking_secgroup_v2" "vpn_only_sg" {
  name        = "vpn-only-security-group"
  description = "Allow only internal communication between instances"
}

resource "openstack_networking_secgroup_rule_v2" "allow_internal_icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "172.17.7.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_only_sg.id
}

resource "openstack_networking_secgroup_rule_v2" "allow_internal_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "172.17.7.0/24"
  security_group_id = openstack_networking_secgroup_v2.vpn_only_sg.id
}

resource "openstack_compute_instance_v2" "instance_1" {
  name        = "vpn-lab-instance-1"
  image_name  = "cirros-0.6.3-x86_64-disk"
  flavor_name = "m1.tiny"

  network {
    uuid        = openstack_networking_network_v2.vpn_lab_network.id
    fixed_ip_v4 = "172.17.7.10"
  }

  security_groups = [openstack_networking_secgroup_v2.vpn_only_sg.name]
  depends_on      = [openstack_networking_subnet_v2.vpn_lab_subnet]
}

resource "openstack_compute_instance_v2" "instance_2" {
  name        = "vpn-lab-instance-2"
  image_name  = "cirros-0.6.3-x86_64-disk"
  flavor_name = "m1.tiny"

  network {
    uuid        = openstack_networking_network_v2.vpn_lab_network.id
    fixed_ip_v4 = "172.17.7.11"
  }

  security_groups = [openstack_networking_secgroup_v2.vpn_only_sg.name]
  depends_on      = [openstack_networking_subnet_v2.vpn_lab_subnet]
}

output "instance_1_ip" {
  value = openstack_compute_instance_v2.instance_1.access_ip_v4
}

output "instance_2_ip" {
  value = openstack_compute_instance_v2.instance_2.access_ip_v4
}


