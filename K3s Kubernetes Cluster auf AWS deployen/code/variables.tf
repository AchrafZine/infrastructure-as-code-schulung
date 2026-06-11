variable "aws_region" {
  description = "AWS region where all resources will be created"
  type        = string
  default     = "eu-west-1"
}

variable "instance_type" {
  description = <<-EOT
    EC2 instance type.
    Recommended: t3.medium (2 vCPU, 4 GB RAM) or higher.
    K3s requires at least 512 MB RAM but 2 GB is the practical minimum
    for a stable single-node cluster with workloads running on it.
    Note: t3.medium is NOT free-tier eligible. Use t3.micro only for quick tests.
  EOT
  type        = string
  default     = "t3.medium"
}

variable "instance_name" {
  description = "Name tag applied to the EC2 instance and all related resources"
  type        = string
  default     = "k3s-node"
}

variable "environment" {
  description = "Environment label used for resource tags (e.g. dev, staging, production)"
  type        = string
  default     = "dev"
}
