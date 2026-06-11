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

variable "key_name" {
  description = "Existing EC2 Key Pair name. If null, one is created automatically."
  type        = string
  default     = null
}

variable "security_group_id" {
  description = "Existing Security Group ID. If null, one is created automatically."
  type        = string
  default     = null
}

variable "ami_id" {
  description = "AMI ID. If empty, latest Ubuntu 22.04 LTS is fetched automatically."
  type        = string
  default     = ""
}

variable "private_key_path" {
  description = "Path to existing private key file. Used only when key_name is set."
  type        = string
  default     = "~/.ssh/labsuser.pem"
}