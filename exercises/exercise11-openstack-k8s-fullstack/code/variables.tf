variable "auth_url" {
  description = "OpenStack Keystone auth URL"
  type        = string
  default     = "http://172.17.7.10/identity"
}

variable "os_username" {
  description = "OpenStack username"
  type        = string
  default     = "demo"
}

variable "os_password" {
  description = "OpenStack password"
  type        = string
  sensitive   = true
}

variable "os_project_name" {
  description = "OpenStack project (tenant) name"
  type        = string
  default     = "demo"
}

variable "os_user_domain_id" {
  description = "Keystone v3 user domain ID"
  type        = string
  default     = "default"
}

variable "os_project_domain_id" {
  description = "Keystone v3 project domain ID"
  type        = string
  default     = "default"
}

variable "os_region_name" {
  description = "OpenStack region name"
  type        = string
  default     = "RegionOne"
}

variable "private_network_id" {
  description = "UUID of the private network"
  type        = string
  default     = "bae86e34-c6f8-41f8-902c-54c3cce4ab67"
}

variable "floating_ip_pool" {
  description = "External network name for floating IP"
  type        = string
  default     = "public"
}

variable "image_id" {
  description = "Ubuntu 22.04 Glance image ID (empty = auto-download)"
  type        = string
  default     = ""
}

variable "flavor_name" {
  description = "OpenStack flavor (≥ 2 GB RAM for k3s)"
  type        = string
  default     = "m1.small"
}

variable "instance_name" {
  description = "Name for the instance and related resources"
  type        = string
  default     = "k8s-fullstack-openstack"
}