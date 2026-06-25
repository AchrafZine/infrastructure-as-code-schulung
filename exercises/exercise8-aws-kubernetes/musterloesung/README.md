# Exercise 6 — Kubernetes Cluster on AWS

Deploys a single-node k3s Kubernetes cluster on AWS EC2 using OpenTofu.

## What It Does

This exercise provisions a production-grade lightweight Kubernetes cluster (k3s) on a single EC2 instance. The entire cluster is created automatically — no manual `kubectl` setup, no SSH key generation. Just `tofu apply`.

**Real-world use case:** Infrastructure teams use IaC (Infrastructure as Code) to provision Kubernetes clusters in a repeatable, auditable way. Every resource (VMs, networking, firewall rules) is defined in version-controlled `.tf` files, eliminating manual configuration errors and enabling disaster recovery via `tofu apply`.

## Prerequisites

- [OpenTofu](../../execise0-setup/musterloesung/README.md) installed
- [AWS CLI + credentials configured](../../../exercises/README.md#aws-cli)

## Deploy

```bash
cd exercises/exercise6-aws-kubernetes/code
tofu init
tofu apply -auto-approve
sleep 120  # wait for k3s to install (2-3 min)
```

## Verify

```bash
# Get the outputs
tofu output

# SSH into the k3s node
ssh -i ./k3s-aws-cluster-key.pem ubuntu@$(tofu output -raw public_ip)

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
instance_id       = "i-xxxxxxxxxxxxxxxxx"
public_ip         = "52.x.x.x"
ssh_command       = "ssh -i ./k3s-aws-cluster-key.pem ubuntu@52.x.x.x"
kubeconfig_command = "scp -i ... ubuntu@52.x.x.x:/etc/rancher/k3s/k3s.yaml ..."
private_key_path  = "./k3s-aws-cluster-key.pem"
```

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `us-east-1` | AWS region |
| `instance_type` | `t3.small` | EC2 instance type (≥2 GB RAM) |
| `instance_name` | `k3s-aws-cluster` | Name tag and key pair name |

## Clean Up

```bash
tofu destroy -auto-approve