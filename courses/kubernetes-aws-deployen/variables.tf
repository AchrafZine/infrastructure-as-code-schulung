variable "aws_region" {
  description = "AWS region where all resources will be created"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = <<-EOT
    EC2 instance type.
    Recommended: t3.medium (2 vCPU, 4 GB RAM) or higher.
    K3s requires at least 1 vCPU and 512 MB RAM, but the control-plane components
    (API server, etcd, scheduler, CoreDNS, Traefik) comfortably fit in 4 GB.
    Note: t3.medium is NOT free-tier eligible. Use t2.micro only for a quick smoke-test
    — the node will be Ready but very little headroom remains for workloads.
  EOT
  type        = string
  default     = "t3.medium"
}

variable "instance_name" {
  description = "Name tag applied to the EC2 instance and all related resources. Also used as the kubectl context name."
  type        = string
  default     = "k8s-cluster"
}

variable "environment" {
  description = "Environment label used for resource tags (e.g. dev, staging, production)"
  type        = string
  default     = "dev"
}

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
