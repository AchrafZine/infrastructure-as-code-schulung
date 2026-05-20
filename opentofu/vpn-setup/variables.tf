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

variable "key_name" {
  description = "Name of the SSH key pair that already exists in AWS"
  type        = string
  default     = "my-key-pair"
}

variable "private_key_path" {
  description = "Path to the local .pem file matching key_name — embedded into the client for SSH key exchange"
  type        = string
  default     = "my-key-pair.pem"
}

variable "vpn_port" {
  description = "UDP port WireGuard listens on"
  type        = number
  default     = 51820
}