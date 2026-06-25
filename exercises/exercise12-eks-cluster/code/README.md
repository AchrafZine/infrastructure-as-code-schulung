# Exercise 10: EKS Cluster with OpenTofu

This exercise deploys a production-ready Amazon EKS (Elastic Kubernetes Service) cluster on AWS using OpenTofu (Terraform-compatible).

## What This Code Does

### Infrastructure Components

1. **VPC Discovery** - Automatically finds your default VPC (or uses a specified one)
2. **Subnet Selection** - Selects subnets across multiple availability zones (excludes us-east-1e which EKS doesn't support)
3. **EKS Cluster** - Creates the Kubernetes control plane with:
   - Public endpoint access
   - Automatic subnet discovery
   - IAM integration via LabRole

4. **Managed Node Group** - Creates worker nodes with:
   - 2 t3.medium instances (configurable)
   - Auto-scaling (min: 1, desired: 2, max: 3)
   - IAM role with EKS permissions

5. **Subnet Tagging** - Tags subnets for EKS load balancer provisioning:
   - `kubernetes.io/role/elb = 1` (public load balancers)
   - `kubernetes.io/role/internal-elb = 1` (internal load balancers)

### Architecture

```
┌─────────────────────────────────────────────────────────┐
│  AWS Account (us-east-1)                                │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  EKS Cluster (my-eks-cluster)                     │  │
│  │  - Control Plane (managed by AWS)                 │  │
│  │  - API Endpoint: public access                    │  │
│  │  - Version: 1.35                                 │  │
│  └──────────────────────────────────────────────────┘  │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  Node Group (my-eks-cluster-node-group)           │  │
│  │  - 2x t3.medium EC2 instances                    │  │
│  │  - Auto-scaling: 1-3 nodes                       │  │
│  │  - IAM Role: LabRole                             │  │
│  └──────────────────────────────────────────────────┘  │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  VPC (vpc-0611ee11cc62cf743)                     │  │
│  │  - 5 public subnets across AZs                   │  │
│  │  - Internet Gateway                              │  │
│  │  - Route tables with IGW access                  │  │
│  └──────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────┘
```

## Prerequisites

- AWS CLI configured with credentials (`aws configure`)
- OpenTofu/Terraform installed (`tofu` or `terraform`)
- AWS Academy environment with LabRole permissions
- SSH key pair for EC2 access (optional, for debugging)

## How to Deploy

### 1. Initialize the project

```bash
cd ~/infrastructure-as-code-schulung/exercises/exercise10-eks-cluster/code
tofu init
```

### 2. Review the deployment plan

```bash
tofu plan
```

### 3. Deploy the infrastructure

```bash
tofu apply -auto-approve
```

**Expected duration:** ~12-15 minutes
- EKS cluster: ~8-9 minutes
- Node group: ~3-4 minutes

### 4. Configure kubectl

After deployment, run the command from the outputs:

```bash
aws eks update-kubeconfig --region us-east-1 --name my-eks-cluster
```

## How to Test

### Verify the cluster is working

```bash
# 1. Configure kubectl (if not already done)
aws eks update-kubeconfig --region us-east-1 --name my-eks-cluster

# 2. Check cluster info
kubectl cluster-info

# 3. List nodes (should show 2 t3.medium instances)
kubectl get nodes

# Expected output:
# NAME                           STATUS   ROLES    AGE   VERSION
# ip-172-31-xx-xx.ec2.internal   Ready    <none>   5m    v1.35
# ip-172-31-yy-yy.ec2.internal   Ready    <none>   5m    v1.35
```

### Deploy a test application

```bash
# 1. Create a test namespace
kubectl create namespace test

# 2. Deploy nginx
kubectl create deployment nginx --image=nginx -n test

# 3. Expose it via NodePort
kubectl expose deployment nginx --port=80 --type=NodePort -n test

# 4. Get the NodePort
kubectl get svc nginx -n test

# 5. Access the app (use the public IP of any node)
# Find node IP:
kubectl get nodes -o wide
# Then access: http://<NODE_PUBLIC_IP>:<NODEPORT>

# 6. Clean up
kubectl delete deployment nginx -n test
kubectl delete svc nginx -n test
kubectl delete namespace test
```

### Check system pods

```bash
# Verify core DNS and networking are working
kubectl get pods -n kube-system

# Expected: coredns, aws-node, kube-proxy pods should be Running
```

## Configuration Variables

You can customize the deployment by creating a `terraform.tfvars` file:

```hcl
# terraform.tfvars
aws_region          = "us-east-1"
vpc_id              = ""  # Leave empty for default VPC
cluster_name        = "my-eks-cluster"
node_instance_type  = "t3.medium"
node_desired_size   = 2
node_max_size       = 3
node_min_size       = 1
availability_zones  = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
iam_role_name       = "LabRole"
```

## Troubleshooting

### Node group fails with "Unhealthy nodes"

This is a known limitation in some AWS Academy environments. The cluster itself works, but managed node groups may fail due to:
- Restricted IAM permissions (missing CNI policy on LabRole)
- Network security group restrictions

**Workaround:** If nodes fail to join, you can still use the cluster with:
- Fargate profiles (if enabled)
- Manual node registration via SSH
- Self-managed node groups with custom IAM roles

### Cluster creation takes long

EKS cluster creation typically takes 8-10 minutes. This is normal AWS behavior.

### kubectl says "cluster unreachable"

Make sure you've run the kubeconfig command:
```bash
aws eks update-kubeconfig --region us-east-1 --name my-eks-cluster
```

## Clean Up

To avoid AWS charges, destroy the infrastructure when done:

```bash
tofu destroy -auto-approve
```

## Key Terraform Outputs

After `tofu apply`, you'll see:

- `cluster_name` - Name of the EKS cluster
- `cluster_endpoint` - API server URL
- `cluster_version` - Kubernetes version
- `node_group_name` - Name of the worker node group
- `kubeconfig_command` - Command to configure kubectl
- `test_commands` - Full list of test commands

## Files

- `main.tf` - Main infrastructure definition
- `variables.tf` - Configurable variables
- `outputs.tf` - Output values after deployment
- `terraform.tfvars.example` - Example configuration

## Next Steps

Once your EKS cluster is running, you can:
1. Deploy the fullstack app from exercises 8/9
2. Install Helm charts (Ingress, Monitoring, etc.)
3. Configure IRSA (IAM Roles for Service Accounts)
4. Set up CI/CD pipelines
5. Deploy production workloads

## References

- [AWS EKS Documentation](https://docs.aws.amazon.com/eks/)
- [OpenTofu AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [EKS Best Practices](https://aws.github.io/aws-eks-best-practices/)