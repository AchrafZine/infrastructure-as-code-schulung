# ─── OpenStack authentication ────────────────────────────────────────────────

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

# ─── OpenStack network ────────────────────────────────────────────────────────

variable "private_network_id" {
  description = "UUID of the private network to attach the instance to"
  type        = string
  # DevStack default private network UUID — update for your environment
  default     = "14af0ead-ae4d-4265-a82c-d4240dda3959"
}

variable "floating_ip_pool" {
  description = "Name of the external network to allocate the floating IP from"
  type        = string
  default     = "public"
}

# ─── OpenStack compute ───────────────────────────────────────────────────────

variable "image_id" {
  description = <<-EOT
    Glance image UUID to boot from (Ubuntu 22.04 LTS).
    Find available images with: openstack image list
    This value is environment-specific — update it for your OpenStack.
  EOT
  type        = string
  # DevStack Ubuntu 22.04 image — update for your environment
  default     = "c493d030-56c8-4626-9067-895338dab982"
}

variable "flavor_name" {
  description = <<-EOT
    OpenStack flavor (instance size).
    Recommended: m1.small (2 GB RAM / 20 GB disk) or larger.
    Running 3 Docker containers + Angular build requires at least 2 GB RAM.
    m1.ubuntu-vpn (1 GB) is too small and may cause OOM errors during the build.
    List available flavors with: openstack flavor list
  EOT
  type        = string
  default     = "m1.small"
}

# ─── Instance metadata ────────────────────────────────────────────────────────

variable "instance_name" {
  description = "Name applied to the instance, key pair, port, floating IP, and security group"
  type        = string
  default     = "fullstack-app"
}

variable "environment" {
  description = "Environment label stored in instance metadata (e.g. dev, staging, production)"
  type        = string
  default     = "production"
}

# ─── App deployment ───────────────────────────────────────────────────────────

variable "app_source_path" {
  description = <<-EOT
    Absolute or relative path to the local directory that contains the fullstack app
    (the folder with docker-compose.yml, backend/, frontend/, database/).
    Defaults to ../../simple-fullstack-app relative to this module, which resolves
    to /home/junior/simple-fullstack-app in the standard project layout.
    Has no effect when git_repo_url is set.
  EOT
  type        = string
  default     = "" # empty = use the default path defined in locals (main.tf)
}

variable "git_repo_url" {
  description = <<-EOT
    Optional: HTTPS URL of a Git repository that contains the fullstack app.
    When set, the instance will clone this repo and run docker compose up --build
    instead of copying files from app_source_path.
    Leave empty (the default) to deploy from the local machine.
    Example: "https://github.com/your-username/simple-fullstack-app.git"
  EOT
  type        = string
  default     = ""
}

variable "compose_services" {
  description = <<-EOT
    Space-separated list of Docker Compose service names to start on deployment.
    Leave empty (the default) to start all services: database, backend, frontend.
    Examples:
      ""                          → starts all three services (default)
      "database"                  → starts only the database
      "database backend"          → starts database + backend (no frontend)
      "database backend frontend" → same as default (explicit version)
  EOT
  type        = string
  default     = "" # empty = all services
}
