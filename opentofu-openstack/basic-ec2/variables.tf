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
  default     = "secret"
}

variable "os_project_name" {
  description = "OpenStack project (tenant) name"
  type        = string
  default     = "demo"
}

variable "private_network_id" {
  description = "ID of the private network to attach the instance to"
  type        = string
  # DevStack default private network
  default     = "14af0ead-ae4d-4265-a82c-d4240dda3959"
}

variable "floating_ip_pool" {
  description = "External network name to allocate floating IP from"
  type        = string
  default     = "public"
}

variable "image_id" {
  description = "Glance image ID to boot from (Ubuntu 22.04)"
  type        = string
  # Existing Ubuntu 22.04 image — avoids re-downloading 600MB
  default     = "c493d030-56c8-4626-9067-895338dab982"
}

variable "flavor_name" {
  description = "OpenStack flavor name. m1.ubuntu-vpn = 1GB RAM / 10GB disk (custom). m1.small = 2GB RAM / 20GB disk."
  type        = string
  default     = "m1.ubuntu-vpn"
}
