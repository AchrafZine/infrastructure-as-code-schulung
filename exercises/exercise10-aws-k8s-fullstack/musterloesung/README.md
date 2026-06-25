# Exercise 8 — Fullstack App on AWS Kubernetes (k3s)

Deploys a single-node k3s cluster on AWS EC2 and runs the complete **simple-fullstack-app** (Angular frontend + Node.js/Express backend + PostgreSQL database) on top of it — all automated with OpenTofu.

## Where the app comes from

The application being deployed lives in the repository at:

```
infrastructure-as-code-schulung/simple-fullstack-app/
├── docker-compose.yml      # Defines the 3 services: database, backend, frontend
├── backend/                # Node.js + Express API (port 3000)
│   ├── Dockerfile          # Builds from node:18-alpine
│   ├── index.js            # REST API: GET/POST/PUT/DELETE /api/tasks
│   └── package.json
├── frontend/               # Angular 17+ task manager UI
│   ├── Dockerfile          # Multi-stage build: node (Angular build) → nginx:alpine
│   ├── nginx.conf          # Proxies /api/ → backend:3000
│   └── src/
└── database/
    └── init.sql            # Creates the tasks table + inserts sample data
```

**In docker-compose**, this app starts with `docker compose up -d --build`.  
**In Kubernetes**, we build the same Docker images, import them into k3s' containerd runtime, and apply Kubernetes manifests.

## What the code does

1. **AWS EC2 instance** (t3.small, Ubuntu 22.04) with a public Elastic IP
2. **k3s** lightweight Kubernetes installed via `user_data`
3. **Docker images** built locally from `simple-fullstack-app/` and imported into k3s
4. **Kubernetes manifests** (in `code/k8s/`) deploy:
   - **PostgreSQL 15** with persistent volume + auto-init script (creates `tasks` table)
   - **Node.js backend** (the actual `index.js` from `simple-fullstack-app/backend/`)
   - **Angular frontend** (the actual built Angular app from `simple-fullstack-app/frontend/`)

All three communicate internally via Kubernetes ClusterIP services.

## Prerequisites

| Tool | Purpose | How to install |
|------|---------|---------------|
| OpenTofu | Infrastructure as Code | [exercise 0 setup](../../exercise0-setup/musterloesung/README.md) |
| AWS CLI | Authenticate to AWS | [AWS CLI setup](../../../exercises/README.md#aws-cli) |
| Docker | Build the application images | https://docs.docker.com/engine/install/ |
| `simple-fullstack-app` | The application source code | Already present in the repo (no git clone needed) |

## Quick Start

```bash
# 1. Go to the exercise directory
cd exercises/exercise8-aws-k8s-fullstack/code

# 2. Initialize OpenTofu
tofu init

# 3. Apply (creates everything: EC2 + k3s + deploys the app)
tofu apply -auto-approve
# Wait ~8–10 min total:
#   ~30 s   EC2 instance boot
#   ~3 min  k3s installation
#   ~5 min  Docker image build + push to k3s + pod startup
```

## Verify

### 1. Check Terraform outputs

```bash
tofu output
```

Expected:
```
app_url          = "http://<public-ip>:30080"
instance_id      = "i-xxxxxxxxxxxxxxxxx"
private_key_path = "./k8s-fullstack-aws-key.pem"
public_ip        = "<public-ip>"
ssh_command      = "ssh -i ./k8s-fullstack-aws-key.pem ubuntu@<public-ip>"
```

### 2. Test the application API

```bash
# Get the public IP
PUBLIC_IP=$(tofu output -raw public_ip)

# Check the frontend is reachable (HTTP 200 = working)
curl -s -o /dev/null -w "%{http_code}" http://$PUBLIC_IP:30080/
# Expected: 200

# Get tasks from the backend API (proves database + backend are working)
curl -s http://$PUBLIC_IP:30080/api/tasks | python3 -m json.tool
```

Expected JSON:
```json
[
    {"id": 3, "title": "Build fullstack app", "description": "Angular + Node.js + PostgreSQL", "completed": false, ...},
    {"id": 2, "title": "Master OpenTofu", "description": "Automate infrastructure", "completed": true, ...},
    {"id": 1, "title": "Learn Kubernetes", "description": "Deploy apps on K8s", "completed": false, ...}
]
```

### 3. SSH into the k3s node and inspect the cluster

```bash
ssh -i ./k8s-fullstack-aws-key.pem ubuntu@$(tofu output -raw public_ip)

# Check k3s is running
sudo kubectl get nodes
# Expected: NAME   STATUS   ROLES                  AGE   VERSION
#           ...    Ready    control-plane,master   Xm    v1.35.x+k3s1

# Check all fullstack-app resources
sudo kubectl get all -n fullstack-app
```

Expected output (all pods should be `Running`):
```
NAME                            READY   STATUS    RESTARTS   AGE
pod/backend-xxx                 1/1     Running   0          Xm
pod/database-xxx                1/1     Running   0          Xm
pod/frontend-xxx                1/1     Running   0          Xm

NAME               TYPE        CLUSTER-IP      PORT(S)        AGE
service/backend    ClusterIP   10.43.x.x       3000/TCP       Xm
service/database   ClusterIP   10.43.x.x       5432/TCP       Xm
service/frontend   NodePort    10.43.x.x       80:30080/TCP   Xm

NAME                       READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/backend    1/1     1            1           Xm
deployment.apps/database   1/1     1            1           Xm
deployment.apps/frontend   1/1     1            1           Xm
```

### 4. Open the Angular frontend in a browser

Navigate to `http://<public-ip>:30080` in your browser. You should see the full **Task Manager** Angular application — not a placeholder page, but the actual built Angular app from `simple-fullstack-app/frontend/`.

## Code Structure

```
exercise8-aws-k8s-fullstack/
├── code/
│   ├── main.tf              # Terraform: EC2 + k3s + file provisioner + kubectl apply
│   ├── variables.tf          # Input variables (region, instance type, name)
│   ├── outputs.tf            # Public IP, SSH command, app URL
│   └── k8s/                  # Kubernetes manifests (deployed via kubectl apply -f)
│       ├── namespace.yaml    # "fullstack-app" namespace
│       ├── database.yaml     # PostgreSQL: PVC + Secret + Deployment + Service + db-init
│       ├── backend.yaml      # Node.js backend: Deployment (image: fullstack-backend:latest) + Service
│       └── frontend.yaml     # Angular frontend: Deployment (image: fullstack-frontend:latest) + NodePort Service
└── musterloesung/
    └── README.md             # This file
```

### main.tf — Resource walkthrough

| Resource | Purpose |
|----------|---------|
| `tls_private_key.k3s_key` | Generates a 4096-bit RSA key pair in memory |
| `aws_key_pair.k3s_keypair` | Registers the public key in AWS for EC2 SSH access |
| `local_file.private_key` | Saves the private key locally as `./k8s-fullstack-aws-key.pem` |
| `data.aws_ami.ubuntu` | Looks up the latest Ubuntu 22.04 LTS AMI |
| `aws_security_group.k3s_sg` | Opens ports 22 (SSH), 80 (HTTP), 6443 (k3s API), 30080 (NodePort frontend) |
| `aws_instance.k3s_node` | EC2 instance; `user_data` installs k3s and waits for the node to become Ready |
| `aws_eip.k3s_eip` | Elastic IP attached to the instance |
| `null_resource.deploy_k8s` | Uploads the k8s manifests, then SSHes in and runs `kubectl apply -f` |

### Kubernetes manifests

| File | Resources | Description |
|------|-----------|-------------|
| `namespace.yaml` | Namespace `fullstack-app` | Isolates all app resources |
| `database.yaml` | PVC, Secret, Deployment, Service | PostgreSQL 15 with init script from `db-init` ConfigMap |
| `backend.yaml` | Deployment, Service | Node.js backend built from `simple-fullstack-app/backend/` |
| `frontend.yaml` | Deployment, Service (NodePort 30080) | Angular frontend built from `simple-fullstack-app/frontend/` |

## Docker image workflow

The Docker images are **built once** on the DevStack host (where Docker is available), saved as tar files, transferred to the EC2 instance, and imported into k3s' containerd runtime using `k3s ctr images import`.

The manifests use `imagePullPolicy: Never` so k3s uses the locally-imported images instead of trying to pull from a registry.

**To rebuild after code changes:**

```bash
# 1. Rebuild images locally
cd ../../simple-fullstack-app
sudo docker build -t fullstack-backend:latest ./backend
sudo docker build -t fullstack-frontend:latest ./frontend

# 2. Save and transfer to the k3s node
sudo docker save fullstack-backend:latest fullstack-frontend:latest -o /tmp/images.tar
PUBLIC_IP=$(cd ../exercises/exercise8-aws-k8s-fullstack/code && tofu output -raw public_ip)
scp -i ../exercises/exercise8-aws-k8s-fullstack/code/k8s-fullstack-aws-key.pem /tmp/images.tar ubuntu@$PUBLIC_IP:/home/ubuntu/

# 3. Import into k3s and restart pods
ssh -i ../exercises/exercise8-aws-k8s-fullstack/code/k8s-fullstack-aws-key.pem ubuntu@$PUBLIC_IP '
  sudo k3s ctr images import /home/ubuntu/images.tar
  sudo kubectl rollout restart deployment -n fullstack-app
'
```

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `us-east-1` | AWS region |
| `instance_type` | `t3.small` | EC2 instance type (≥2 GB RAM) |
| `instance_name` | `k8s-fullstack-aws` | Name tag for all resources |

## Clean Up

```bash
tofu destroy -auto-approve