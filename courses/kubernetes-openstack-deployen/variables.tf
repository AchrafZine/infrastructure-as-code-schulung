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

variable "os_user_domain_id" {
  description = "Keystone domain ID for the user (required for Keystone v3). DevStack default is 'default'."
  type        = string
  default     = "default"
}

variable "os_project_domain_id" {
  description = "Keystone domain ID for the project (required for Keystone v3). DevStack default is 'default'."
  type        = string
  default     = "default"
}

variable "os_region_name" {
  description = "OpenStack region name"
  type        = string
  default     = "RegionOne"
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
    Recommended: m1.small (2 GB RAM) or larger.
    K3s requires at least 1 vCPU / 512 MB RAM, but the control-plane components
    (API server, etcd, scheduler, CoreDNS, Traefik) need headroom for real workloads.
    m1.medium (4 GB RAM), if available, gives a more comfortable margin.
    List available flavors with: openstack flavor list
  EOT
  type        = string
  default     = "m1.small"
}

# ─── Instance metadata ────────────────────────────────────────────────────────

variable "instance_name" {
  description = "Name applied to the instance, key pair, port, floating IP, security group, and used as the kubectl context name"
  type        = string
  default     = "k8s-cluster"
}

variable "environment" {
  description = "Environment label stored in instance metadata (e.g. dev, staging, production)"
  type        = string
  default     = "dev"
}

# ─── Kubernetes (K3s) ──────────────────────────────────────────────────────────

variable "k3s_version" {
  description = <<-EOT
    K3s version to install.
    Leave empty (the default) to install the latest stable release.
    Pin a specific version for reproducible deployments, e.g. "v1.29.4+k3s1".
    Available versions: https://github.com/k3s-io/k3s/releases
  EOT
  type        = string
  default     = ""
}

# ─── DevStack networking ───────────────────────────────────────────────────────

variable "devstack_host_ip" {
  description = <<-EOT
    External IP of the DevStack host machine (e.g. 172.17.7.10).
    The floating IP (172.24.4.x) is only reachable from the DevStack host itself.
    A DNAT iptables rule is added by local-exec to forward the Kubernetes API
    (6443), Traefik ingress (80/443), and the NodePort range (30000-32767) from
    this IP to the VM's floating IP, making the cluster reachable from any
    machine on the university network.
    This IP is also added as a TLS SAN on the K3s API server certificate.
  EOT
  type    = string
  default = "172.17.7.10"
}
