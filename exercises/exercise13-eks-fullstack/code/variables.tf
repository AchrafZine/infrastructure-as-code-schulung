variable "aws_region" {
  description = "AWS region where resources will be deployed"
  type        = string
  default     = "us-east-1"
}

variable "vpc_id" {
  description = "ID of the existing VPC to use for the EKS cluster (leave empty to use the default VPC)"
  type        = string
  default     = ""
}

variable "availability_zones" {
  description = "Availability zones to include (us-east-1e is excluded — not supported by EKS)"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
}

variable "iam_role_name" {
  description = "IAM role used by EKS cluster and nodes (LabRole in AWS Academy environments)"
  type        = string
  default     = "LabRole"
}

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "exercise11-eks-cluster"
}

variable "node_instance_type" {
  description = "EC2 instance type for worker nodes (t3.medium gives 2 vCPU / 4 GB — enough for the fullstack app)"
  type        = string
  default     = "t3.medium"
}

variable "node_desired_size" {
  description = "Desired number of worker nodes"
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 1
}

variable "node_group_name" {
  description = "Name of the EKS managed node group (set this to the existing group name if importing)"
  type        = string
  default     = ""
}
