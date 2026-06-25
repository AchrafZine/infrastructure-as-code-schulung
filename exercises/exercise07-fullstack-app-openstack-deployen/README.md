# Fullstack App — OpenStack Deployment with OpenTofu

Deploys the `simple-fullstack-app` (Angular + Node.js + PostgreSQL) on an OpenStack instance with Docker Compose.

The floating IP is internal to OpenStack — a DNAT rule automatically forwards the DevStack host IP (`172.17.7.10:8080`) to the instance so the app is reachable from any browser on the university network.

## Prerequisites

- [OpenTofu](../../exercises/execise0-setup/musterloesung/README.md) installed
- [DevStack installed + Ubuntu image uploaded](../../exercises/README.md#openstack-devstack)
- `simple-fullstack-app` available locally (default: `../../simple-fullstack-app`)

## Quick Start

```bash
cd courses/fullstack-app-openstack-deployen
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars — set private_network_id, image_id
tofu init
tofu apply
```

Deployment takes ~5–10 minutes (Docker + Angular build). Open the output `app_url` in your browser.

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `private_network_id` | *(DevStack UUID)* | Private network UUID |
| `image_id` | *(Ubuntu 22.04 UUID)* | Glance image ID |
| `flavor_name` | `m1.small` | Instance flavor (≥2 GB RAM) |
| `instance_name` | `fullstack-app` | Name tag |
| `app_source_path` | `""` | Local app path |
| `git_repo_url` | `""` | Git URL (empty = deploy from local) |

## Clean Up

```bash
tofu destroy