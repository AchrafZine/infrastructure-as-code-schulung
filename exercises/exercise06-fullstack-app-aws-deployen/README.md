# Fullstack App — AWS Deployment with OpenTofu

Deploys the `simple-fullstack-app` (Angular + Node.js + PostgreSQL) on an AWS EC2 instance with Docker Compose.

## Prerequisites

- [OpenTofu](../../exercises/execise0-setup/musterloesung/README.md) installed
- [AWS CLI + credentials configured](../../exercises/README.md#aws-cli)
- `simple-fullstack-app` available locally (default: `../../simple-fullstack-app`)

## Quick Start

```bash
cd courses/fullstack-app-aws-deployen
cp terraform.tfvars.example terraform.tfvars  # defaults work out of the box
tofu init
tofu apply
```

Open the output `app_url` in your browser.

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `us-east-1` | AWS region |
| `instance_type` | `t3.small` | EC2 instance type (≥2 GB RAM) |
| `instance_name` | `fullstack-app` | Name tag |
| `app_source_path` | `""` | Local app path (empty = default) |
| `git_repo_url` | `""` | Git URL (empty = deploy from local) |

## Clean Up

```bash
tofu destroy