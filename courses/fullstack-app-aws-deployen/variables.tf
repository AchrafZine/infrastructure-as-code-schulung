variable "aws_region" {
  description = "AWS region where all resources will be created"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = <<-EOT
    EC2 instance type.
    Recommended: t3.small (2 GB RAM) or higher.
    Running 3 Docker containers (Angular/nginx, Node.js, PostgreSQL) plus building
    the Angular image at deploy time can exceed the 1 GB of a t2.micro.
    Note: t3.small is NOT free-tier eligible. Use t2.micro only for quick tests.
  EOT
  type        = string
  default     = "t3.small"
}

variable "instance_name" {
  description = "Name tag applied to the EC2 instance and all related resources"
  type        = string
  default     = "fullstack-app"
}

variable "environment" {
  description = "Environment label used for resource tags (e.g. dev, staging, production)"
  type        = string
  default     = "production"
}

variable "app_source_path" {
  description = <<-EOT
    Absolute or relative path to the local directory that contains the fullstack app
    (the folder with docker-compose.yml, backend/, frontend/, database/).
    Defaults to ../../simple-fullstack-app relative to this module, which resolves
    to /home/junior/simple-fullstack-app when running from the standard project layout.
    Has no effect when git_repo_url is set.
  EOT
  type        = string
  default     = "" # empty = use the default path defined in locals (main.tf)
}

variable "git_repo_url" {
  description = <<-EOT
    Optional: HTTPS URL of a Git repository that contains the fullstack app.
    When set, the instance will clone this repo and run docker compose up --build
    instead of copying files from app_source_path.
    Leave empty (the default) to deploy from the local machine.
    Example: "https://github.com/your-username/simple-fullstack-app.git"
  EOT
  type        = string
  default     = ""
}

variable "compose_services" {
  description = <<-EOT
    Space-separated list of Docker Compose service names to start on deployment.
    Leave empty (the default) to start all services: database, backend, frontend.
    Examples:
      ""                        → starts all three services (default)
      "database"                → starts only the database
      "database backend"        → starts database + backend (no frontend)
      "database backend frontend" → same as default (explicit version)
  EOT
  type        = string
  default     = "" # empty = all services
}
