# Exercise 11: EKS Cluster with Fullstack App Deployment

This exercise is **fully self-contained**: it creates its own EKS cluster from scratch and then builds, pushes, and deploys the fullstack application (Angular + Node.js + PostgreSQL) to that cluster. It does **not** depend on Exercise 10 or any other exercise.

## What This Code Does

### Infrastructure Components

1. **EKS Cluster** - Creates a Kubernetes control plane (self-contained, no external cluster needed)
2. **Managed Node Group** - Creates worker nodes
3. **ECR Repositories** - Creates two AWS ECR (Elastic Container Registry) repositories:
   - `exercise11-eks-cluster-backend` - for the Node.js backend
   - `exercise11-eks-cluster-frontend` - for the Angular frontend
4. **Docker Build & Push** - Automatically:
   - Builds Docker images from `simple-fullstack-app/backend` and `simple-fullstack-app/frontend`
   - Pushes images to ECR
5. **Kubernetes Deployment** - Automatically deploys the fullstack app:
   - Namespace: `fullstack-app`
   - PostgreSQL database with init SQL
   - Backend API (Node.js)
   - Frontend (Angular + Nginx)

### Architecture

```
┌─────────────────────────────────────────────────────────┐
│  AWS Account (us-east-1)                                │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  ECR Repositories                                 │  │
│  │  - exercise11-eks-cluster-backend                │  │
│  │  - exercise11-eks-cluster-frontend               │  │
│  └──────────────────────────────────────────────────┘  │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  EKS Cluster (exercise11-eks-cluster)             │  │
│  │  - Control Plane                                  │  │
│  │  - 1x t3.medium worker node                      │  │
│  └──────────────────────────────────────────────────┘  │
│                                                          │
│  ┌──────────────────────────────────────────────────┐  │
│  │  Kubernetes Namespace: fullstack-app              │  │
│  │  ┌────────────────────────────────────────────┐  │  │
│  │  │  PostgreSQL (database)                      │  │  │
│  │  │  - Port: 5432                               │  │  │
│  │  │  - Init SQL from ConfigMap                  │  │  │
│  │  └────────────────────────────────────────────┘  │  │
│  │  ┌────────────────────────────────────────────┐  │  │
│  │  │  Backend (Node.js API)                      │  │  │
│  │  │  - Port: 3000                               │  │  │
│  │  │  - Image: ECR backend                       │  │  │
│  │  └────────────────────────────────────────────┘  │  │
│  │  ┌────────────────────────────────────────────┐  │  │
│  │  │  Frontend (Angular + Nginx)                 │  │  │
│  │  │  - Port: 30080 (NodePort)                   │  │  │
│  │  │  - Image: ECR frontend                      │  │  │
│  │  └────────────────────────────────────────────┘  │  │
│  └──────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────┘
```

## Prerequisites

- AWS CLI configured with credentials (`aws configure`)
- OpenTofu/Terraform installed (`tofu` or `terraform`)
- Docker installed and running locally
- AWS Academy environment with LabRole permissions
- Sufficient disk space for Docker images (~500MB)

## How to Deploy

### 1. Initialize the project

```bash
cd ~/infrastructure-as-code-schulung/exercises/exercise11-eks-fullstack/code
tofu init
```

### 2. Review the deployment plan

```bash
tofu plan
```

### 3. Deploy everything (cluster + app)

```bash
tofu apply -auto-approve
```

**Expected duration:** ~20-25 minutes total
- EKS cluster: ~8-9 minutes
- Node group: ~3-4 minutes
- ECR creation: ~1 minute
- Docker build & push: ~5-7 minutes
- Kubernetes deployment: ~2-3 minutes

## How to Test

### 1. Check the cluster and app

```bash
# Configure kubectl (if not already done)
aws eks update-kubeconfig --region us-east-1 --name exercise11-eks-cluster

# Check cluster nodes
kubectl get nodes

# Check deployed application
kubectl get pods,svc -n fullstack-app

# Expected output:
# NAME                            READY   STATUS    RESTARTS   AGE
# backend-xxxxx-xxxxx            1/1     Running   0          2m
# database-xxxxx-xxxxx           1/1     Running   0          3m
# frontend-xxxxx-xxxxx           1/1     Running   0          2m
#
# NAME                 TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
# backend              ClusterIP  10.100.xx.xx    <none>        3000/TCP       2m
# database             ClusterIP  10.100.yy.yy    <none>        5432/TCP       3m
# frontend             NodePort   10.100.zz.zz    <none>        80:30080/TCP   2m
```

### 2. Access the app via port-forward

The EKS node security group blocks direct access to the NodePort. The simplest way to access the app is with `kubectl port-forward`, which creates a tunnel from your machine to the frontend service inside the cluster:

```bash
# Forward the frontend service to localhost:8080
kubectl port-forward -n fullstack-app svc/frontend 8080:80
```

This keeps running in the foreground. While it's active:

- **Open the app in your browser:** http://localhost:8080
- **Test the backend API** (in another terminal):

```bash
curl http://localhost:8080/api/tasks

# Expected: JSON array with tasks from PostgreSQL
# [{"id":1,"title":"Learn Docker",...},{"id":2,"title":"Build Angular app",...},{"id":3,"title":"Setup PostgreSQL",...}]
```

Press `Ctrl+C` to stop the port-forward when done.

### 3. Check application logs (optional)

```bash
kubectl logs -l app=backend  -n fullstack-app -f
kubectl logs -l app=database -n fullstack-app -f
kubectl logs -l app=frontend -n fullstack-app -f
```

## Configuration Variables

You can customize the deployment by creating a `terraform.tfvars` file (see `terraform.tfvars.example`):

```hcl
# terraform.tfvars
aws_region          = "us-east-1"
vpc_id              = ""  # Leave empty for default VPC
cluster_name        = "exercise11-eks-cluster"
node_instance_type  = "t3.medium"
node_desired_size   = 1
node_max_size       = 2
node_min_size       = 1
availability_zones  = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
iam_role_name       = "LabRole"
```

## Key Terraform Outputs

After `tofu apply`, you'll see:

- `cluster_name` - Name of the EKS cluster
- `cluster_endpoint` - API server URL
- `cluster_version` - Kubernetes version
- `ecr_backend_url` - ECR repository URL for backend
- `ecr_frontend_url` - ECR repository URL for frontend
- `test_commands` - Commands to test the cluster and fullstack app

## How It Works

### Image Build Process

1. **ECR Repositories** are created first
2. **Docker images** are built locally:
   - Backend: `simple-fullstack-app/backend/Dockerfile`
   - Frontend: `simple-fullstack-app/frontend/Dockerfile`
3. **Images are pushed** to ECR with `:latest` tag
4. **Kubernetes manifests** are modified via `sed` to replace:
   - `fullstack-backend:latest` → `<ECR_BACKEND_URL>:latest`
   - `fullstack-frontend:latest` → `<ECR_FRONTEND_URL>:latest`
   - Remove `imagePullPolicy: Never` (not needed for ECR)
5. **Manifests are applied** to the cluster

### Kubernetes Resources Deployed

- **Namespace**: `fullstack-app`
- **StorageClass**: `gp2-immediate` - gp2 with Immediate volume binding
- **ConfigMap**: `db-init` - SQL initialization script
- **Secret**: `postgres-secret` - Database credentials
- **PersistentVolumeClaim**: `postgres-pvc` - 1Gi storage
- **Deployment**: `database` - PostgreSQL container (1 replica)
- **Service**: `database` - ClusterIP on port 5432
- **Deployment**: `backend` - Node.js API (1 replica)
- **Service**: `backend` - ClusterIP on port 3000
- **Deployment**: `frontend` - Angular + Nginx (1 replica)
- **Service**: `frontend` - NodePort on port 30080

## Troubleshooting

### Images fail to build/push

Make sure Docker is running:
```bash
docker ps
```

### Pods stuck in Pending or ContainerCreating

Check pod events:
```bash
kubectl describe pod -l app=database -n fullstack-app
kubectl get events -n fullstack-app --sort-by='.lastTimestamp'
```

### Can't access the frontend

1. Make sure the NodePort service exists:
   ```bash
   kubectl get svc frontend -n fullstack-app
   ```

2. Make sure security groups allow port 30080:
   ```bash
   # Get the node security group from the EKS console or:
   aws ec2 describe-security-groups --filters Name=group-name,Values=*node*
   ```

3. Check if the node has a public IP:
   ```bash
   kubectl get nodes -o wide
   ```

### Database connection errors

Check backend logs:
```bash
kubectl logs -l app=backend -n fullstack-app
```

Make sure the database pod is running and the service is accessible.

## Clean Up

To avoid AWS charges, destroy the infrastructure when done:

```bash
tofu destroy -auto-approve
```

**Note:** This will delete:
- EKS cluster and node group
- ECR repositories (and all images)
- All Kubernetes resources

## Files

- `main.tf` - Main infrastructure definition (EKS + ECR + deployment)
- `variables.tf` - Configurable variables
- `outputs.tf` - Output values after deployment
- `terraform.tfvars.example` - Example configuration

## Next Steps

Once the fullstack app is running, you can:
1. Add an Ingress controller (ALB/Nginx) for easier access
2. Set up SSL/TLS with cert-manager
3. Configure Horizontal Pod Autoscaling
4. Add monitoring with Prometheus/Grafana
5. Implement CI/CD with GitHub Actions

## References

- [AWS EKS Documentation](https://docs.aws.amazon.com/eks/)
- [AWS ECR Documentation](https://docs.aws.amazon.com/ecr/)
- [OpenTofu AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [Kubernetes Documentation](https://kubernetes.io/docs/)