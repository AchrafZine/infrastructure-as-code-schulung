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
  # DevStack 'private' network UUID (alpha install)
  default     = "71b5b618-5cef-43de-8eba-641673cb6107"
}

variable "floating_ip_pool" {
  description = "External network name to allocate floating IP from"
  type        = string
  default     = "public"
}

variable "image_id" {
  description = "Glance image ID to boot from (Ubuntu 22.04)"
  type        = string
  # Ubuntu-22.04 image UUID (alpha install)
  default     = "a04592b9-31f2-44e8-b37b-65a0996e66ed"
}

variable "flavor_name" {
  description = "OpenStack flavor name. m1.small = 2GB RAM / 20GB disk (recommended, exists on every DevStack). m1.ubuntu-vpn = 1GB RAM / 10GB disk (custom flavor, not on all installs)."
  type        = string
  default     = "m1.small"
}
