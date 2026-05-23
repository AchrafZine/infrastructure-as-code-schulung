# Terraform/OpenTofu configuration block
# Defines required providers and their versions
terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"  # Local provider for file operations
      version = "~> 2.4"           # Version constraint (any 2.4.x)
    }
  }
}

# Local_file resource - creates a file on the local filesystem
# The name "hello" is an INTERNAL identifier for OpenTofu (not the actual filename)
resource "local_file" "hello" {
  content  = "Hello IaC"                    # Content to write into the file
  filename = "${path.module}/hello.txt"     # Actual filename on disk (hello.txt)
}

# Note: 
# - "hello" (after local_file) is an internal label/identifier
# - "hello.txt" is the real file name created on your computer
# - These two names are completely independent!
