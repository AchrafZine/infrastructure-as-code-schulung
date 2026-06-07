variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "ami_id" {
  description = "Optional AMI ID override. Leave empty to use the latest Ubuntu 22.04 LTS AMI automatically."
  type        = string
  default     = ""
}

variable "instance_type" {
  description = "EC2 instance type (t2.micro is free-tier eligible)"
  type        = string
  default     = "t2.micro"
}

variable "vpn_port" {
  description = "UDP port WireGuard listens on"
  type        = number
  default     = 51820
}