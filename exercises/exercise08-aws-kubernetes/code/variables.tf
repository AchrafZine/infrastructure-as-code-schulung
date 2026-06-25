variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type (t3.small = 2 GB RAM, minimum for k3s)"
  type        = string
  default     = "t3.small"
}

variable "instance_name" {
  description = "Name tag for the EC2 instance (also used for key pair name)"
  type        = string
  default     = "k3s-aws-cluster"
}