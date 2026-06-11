variable "aws_region" {
  description = "AWS region where all resources will be created"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.medium"
}

variable "instance_name" {
  description = "Name tag applied to the EC2 instance and all related resources"
  type        = string
  default     = "k3s-node"
}

variable "environment" {
  description = "Environment label used for resource tags"
  type        = string
  default     = "dev"
}