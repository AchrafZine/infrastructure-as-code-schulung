variable "auth_url" {
  description = "OpenStack Keystone authentication URL"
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

variable "os_user_domain_id" {
  description = "Keystone v3 domain ID for the user. DevStack default is 'default'."
  type        = string
  default     = "default"
}

variable "os_project_domain_id" {
  description = "Keystone v3 domain ID for the project. DevStack default is 'default'."
  type        = string
  default     = "default"
}

variable "os_region_name" {
  description = "OpenStack region name"
  type        = string
  default     = "RegionOne"
}

variable "private_network_id" {
  description = "ID of the private network to attach both instances to (the 'private' network in DevStack)"
  type        = string
  default     = "14af0ead-ae4d-4265-a82c-d4240dda3959"
}

variable "floating_ip_pool" {
  description = "Name of the external network to allocate the server floating IP from"
  type        = string
  default     = "public"
}

variable "image_id" {
  description = "Glance image ID for Ubuntu 22.04. Leave empty to auto-download (~600MB). Set to an existing image ID to skip download."
  type        = string
  default     = ""
}

variable "flavor_name" {
  description = "OpenStack flavor for both instances. Must have at least 1GB RAM and 10GB disk."
  type        = string
  default     = "m1.small"
}

variable "key_pair_name" {
  description = "Name for the SSH key pair OpenTofu creates in OpenStack. The private key is saved as <key_pair_name>.pem in this directory."
  type        = string
  default     = "vpn-lab-key"
}

variable "vpn_port" {
  description = "UDP port the VPN tunnel listens on"
  type        = number
  default     = 51820
}