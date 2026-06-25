# Exercise 9 — Fullstack App on OpenStack Kubernetes (k3s)

Deploys a single-node k3s cluster on an OpenStack VM and runs the complete **simple-fullstack-app** (Angular frontend + Node.js/Express backend + PostgreSQL database) on top of it — all automated with OpenTofu.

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

1. **OpenStack VM** (m1.small, Ubuntu 22.04) with a floating IP
2. **k3s** lightweight Kubernetes installed via `user_data` (with DNS fix for DevStack)
3. **iptables DNAT** rules set up via `local-exec` so the app is reachable from any machine on the network via `http://172.17.7.10:30080`
4. **Docker images** built locally from `simple-fullstack-app/` and imported into k3s
5. **Kubernetes manifests** (in `code/k8s/`) deploy:
   - **PostgreSQL 15** with persistent volume + auto-init script (creates `tasks` table)
   - **Node.js backend** (the actual `index.js` from `simple-fullstack-app/backend/`)
   - **Angular frontend** (the actual built Angular app from `simple-fullstack-app/frontend/`)

All three communicate internally via Kubernetes ClusterIP services.

## Prerequisites

| Tool | Purpose | How to install |
|------|---------|---------------|
| OpenTofu | Infrastructure as Code | [exercise 0 setup](../../exercise0-setup/musterloesung/README.md) |
| DevStack | OpenStack environment | [DevStack setup](../../../exercises/README.md#openstack-devstack) |
| Ubuntu image in Glance | Boot the VM | Upload via `openstack image create` (see setup guide) |
| Docker | Build the application images | `sudo apt-get install docker.io` |
| `simple-fullstack-app` | The application source code | Already present in the repo (no git clone needed) |

## Quick Start

```bash
# 1. Go to the exercise directory
cd exercises/exercise9-openstack-k8s-fullstack/code

# 2. Copy and edit terraform.tfvars
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars — set os_password (default: "secret")
# Set image_id to an existing Ubuntu 22.04 Glance image UUID
#   Find with: source /opt/stack/devstack/openrc demo demo
#              openstack image list -c ID -c Name -c Status

# 3. Initialize OpenTofu
tofu init

# 4. Apply (creates everything: VM + k3s + DNAT + deploys the app)
tofu apply -auto-approve
# Wait ~12–15 min total:
#   ~40 s   VM boot
#   ~5 min  k3s installation
#   ~5 min  Docker image build + push to k3s + pod startup
```

### Setting `image_id` to avoid download failures

The default value `image_id = ""` instructs OpenTofu to download the Ubuntu 22.04 cloud image on every apply. In some DevStack environments the Glance image upload may fail with a 502 Bad Gateway error. To avoid this, set `image_id` to an existing Glance image UUID:

```hcl
# terraform.tfvars
image_id = "57843cd7-8a69-41aa-a61d-f7893f2e97e0"
```

## Verify

### 1. Check Terraform outputs

```bash
tofu output
```

Expected:
```
app_url       = "http://172.24.4.x:30080"     # Works from DevStack host only
app_url_host  = "http://172.17.7.10:30080"    # Works from any machine on the network (via DNAT)
floating_ip   = "172.24.4.x"
private_key_path = "./k8s-fullstack-openstack-key.pem"
ssh_command   = "ssh -i ./k8s-fullstack-openstack-key.pem ubuntu@172.24.4.x"
```

### 2. Test the application API

```bash
# Use the host IP URL (reachable from anywhere on the network)
HOST_URL=$(tofu output -raw app_url_host)

# Check the frontend is reachable (HTTP 200 = working)
curl -s -o /dev/null -w "%{http_code}" $HOST_URL
# Expected: 200

# Get tasks from the backend API (proves database + backend are working)
curl -s $HOST_URL/api/tasks | python3 -m json.tool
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
ssh -i ./k8s-fullstack-openstack-key.pem ubuntu@$(tofu output -raw floating_ip)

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

Open **`http://172.17.7.10:30080`** in your browser. You should see the full **Task Manager** Angular application — the actual built Angular app from `simple-fullstack-app/frontend/`.

## Code Structure

```
exercise9-openstack-k8s-fullstack/
├── code/
│   ├── main.tf              # Terraform: VM + k3s + file provisioner + kubectl apply + DNAT
│   ├── variables.tf          # Input variables (OpenStack auth, network, flavor)
│   ├── outputs.tf            # Floating IP, SSH command, app URL (floating + host)
│   ├── terraform.tfvars      # Active variable values (do not commit to Git)
│   ├── terraform.tfvars.example  # Template for terraform.tfvars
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
| `openstack_images_image_v2.ubuntu_2204` | Downloads Ubuntu 22.04 cloud image (only if `image_id` is empty) |
| `openstack_compute_keypair_v2.k3s_key` | Generates SSH key pair server-side in OpenStack |
| `local_sensitive_file.private_key` | Saves the private key locally as `./k8s-fullstack-openstack-key.pem` |
| `openstack_networking_secgroup_v2.k3s_sg` | Security group for the k3s cluster |
| `openstack_networking_secgroup_rule_v2.*` | Opens ports 22 (SSH), 80 (HTTP), 30080 (NodePort) |
| `openstack_networking_port_v2.k3s_port` | Network port with the security group attached |
| `openstack_networking_floatingip_v2.k3s_fip` | Floating IP bound to the port |
| `openstack_compute_instance_v2.k3s_node` | VM with `user_data` that fixes DNS and installs k3s |
| `null_resource.deploy_k8s` | Uploads k8s manifests, applies them via `kubectl apply -f`, then sets up iptables DNAT |

### Kubernetes manifests

| File | Resources | Description |
|------|-----------|-------------|
| `namespace.yaml` | Namespace `fullstack-app` | Isolates all app resources |
| `database.yaml` | PVC, Secret, Deployment, Service | PostgreSQL 15 with init script from `db-init` ConfigMap |
| `backend.yaml` | Deployment, Service | Node.js backend built from `simple-fullstack-app/backend/` |
| `frontend.yaml` | Deployment, Service (NodePort 30080) | Angular frontend built from `simple-fullstack-app/frontend/` |

### iptables DNAT (how the app is reachable externally)

OpenStack floating IPs (`172.24.4.x`) are only routable from the DevStack host itself. A `local-exec` provisioner automatically sets up iptables DNAT rules to forward traffic from the DevStack host IP (`172.17.7.10:30080`) to the VM's floating IP (`172.24.4.x:30080`). This is the same pattern used in `courses/fullstack-app-openstack-deployen`.

### DNS fix in `user_data`

DevStack environments often have broken DNS resolution inside VMs. The `user_data` script:
1. Disables `systemd-resolved`
2. Replaces `/etc/resolv.conf` with Google DNS (`8.8.8.8`, `1.1.1.1`)
3. Retries the k3s install once if the first attempt fails

## Docker image workflow

The Docker images are **built once** on the DevStack host (where Docker is available), saved as tar files, transferred to the OpenStack VM, and imported into k3s' containerd runtime using `k3s ctr images import`.

The manifests use `imagePullPolicy: Never` so k3s uses the locally-imported images instead of trying to pull from a registry.

**To rebuild after code changes:**

```bash
# 1. Rebuild images locally
cd ../../simple-fullstack-app
sudo docker build -t fullstack-backend:latest ./backend
sudo docker build -t fullstack-frontend:latest ./frontend

# 2. Save and transfer to the k3s node
sudo docker save fullstack-backend:latest fullstack-frontend:latest -o /tmp/images.tar
FIP=$(cd ../exercises/exercise9-openstack-k8s-fullstack/code && tofu output -raw floating_ip)
scp -i ../exercises/exercise9-openstack-k8s-fullstack/code/k8s-fullstack-openstack-key.pem /tmp/images.tar ubuntu@$FIP:/home/ubuntu/

# 3. Import into k3s and restart pods
ssh -i ../exercises/exercise9-openstack-k8s-fullstack/code/k8s-fullstack-openstack-key.pem ubuntu@$FIP '
  sudo k3s ctr images import /home/ubuntu/images.tar
  sudo kubectl rollout restart deployment -n fullstack-app
'
```

## Configurable Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `auth_url` | `http://172.17.7.10/identity` | Keystone authentication URL |
| `os_username` | `demo` | OpenStack username |
| `os_password` | — | OpenStack password (required, no default in example) |
| `os_project_name` | `demo` | Project (tenant) name |
| `os_user_domain_id` | `default` | Keystone v3 user domain ID |
| `os_project_domain_id` | `default` | Keystone v3 project domain ID |
| `os_region_name` | `RegionOne` | OpenStack region |
| `private_network_id` | `bae86e34-c6f8-…` | UUID of the private network |
| `floating_ip_pool` | `public` | External network for floating IP |
| `image_id` | `""` (auto-download) | Ubuntu 22.04 Glance image UUID |
| `flavor_name` | `m1.small` | Instance flavor (≥2 GB RAM) |
| `instance_name` | `k8s-fullstack-openstack` | Name for all resources |

## Clean Up

```bash
tofu destroy -auto-approve