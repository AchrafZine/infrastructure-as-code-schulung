# Exercise 7 — Kubernetes Cluster on OpenStack

Deploys a single-node k3s Kubernetes cluster on OpenStack using OpenTofu.

## What It Does

This exercise provisions a lightweight Kubernetes cluster (k3s) on an OpenStack VM. The entire setup is automated — SSH key generation, security groups, floating IP, and k3s installation via `user_data`. After deploy, you have a fully functional Kubernetes control plane ready to run workloads.

**Real-world use case:** Organizations running private clouds (OpenStack) use IaC to provision on-premise Kubernetes clusters. The same `main.tf` can be adapted for production multi-node clusters by increasing the instance count and adding worker nodes. IaC ensures every environment (dev, staging, production) is identical.

## Prerequisites

- [OpenTofu](../../execise0-setup/musterloesung/README.md) installed
- [DevStack installed + Ubuntu image uploaded](../../../exercises/README.md#openstack-devstack)

## Deploy

```bash
cd exercises/exercise7-openstack-kubernetes/code
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars — set os_password, private_network_id, image_id
tofu init
tofu apply -auto-approve
# Wait ~5 min for VM boot + k3s install
```

## Verify

```bash
# Get the outputs
tofu output

# SSH into the k3s node
ssh -i ./k3s-openstack-cluster-key.pem ubuntu@$(tofu output -raw floating_ip)

# Check Kubernetes
kubectl get nodes
# Expected: NAME  STATUS  ROLES           AGE  VERSION
#          ...   Ready   control-plane    Xm   v1.35.x+k3s1

kubectl get pods -n test
# Expected: nginx-test-...  1/1  Running
```

## Expected Output

```
$ tofu output
floating_ip        = "172.24.4.x"
ssh_command        = "ssh -i ./k3s-openstack-cluster-key.pem ubuntu@172.24.4.x"
kubeconfig_command = "scp -i ... ubuntu@172.24.4.x:/etc/rancher/k3s/k3s.yaml ..."
private_key_path   = "./k3s-openstack-cluster-key.pem"
```

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `auth_url` | `http://172.17.7.10/identity` | Keystone URL |
| `os_username` | `demo` | OpenStack user |
| `os_password` | — | OpenStack password (required, no default) |
| `os_project_name` | `demo` | Project name |
| `private_network_id` | *(DevStack UUID)* | Private network UUID |
| `floating_ip_pool` | `public` | External network |
| `image_id` | `""` (auto-download) | Ubuntu 22.04 image UUID |
| `flavor_name` | `m1.small` | Instance flavor (≥2 GB RAM) |
| `instance_name` | `k3s-openstack-cluster` | Name tag |

## Clean Up

```bash
tofu destroy -auto-approve