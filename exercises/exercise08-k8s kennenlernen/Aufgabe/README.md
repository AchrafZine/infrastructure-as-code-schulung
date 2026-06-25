# K8s — Kubernetes kennenlernen with Minikube

This guide sets up a **local Kubernetes cluster** using Minikube and walks you through
the essential kubectl commands — no cloud account, no external infrastructure required.

| Software              | Role                                        |
|-----------------------|---------------------------------------------|
| Kubernetes-Cluster    | Container Runtime / Hypervisor              |
| kubectl               | Kubernetes CLI                              |
| Minikube              | Local Kubernetes Cluster                    |
| Git                   | Clone the GitLab repository                 |

---

## Architecture overview

```
Your machine
      │
      │  kubectl / curl / ssh
      ▼
┌─────────────────────────────────┐
│  Minikube Node                  │
│  Role: control-plane            │
│  Status: Ready                  │
│                                 │
│  Namespaces:                    │
│  ├── kube-system  (system pods) │
│  ├── kube-public                │
│  ├── kube-node-lease            │
│  └── default      (user pods)   │
└─────────────────────────────────┘
```

**What this lab covers:**
- Connecting to a local Kubernetes cluster
- Listing Nodes and checking their status
- Inspecting running Pods across all Namespaces
- Understanding the difference between Node, Pod, and Namespace

---

## Part 1 — Prerequisites: everything to do before `minikube start`

### Step 1 — Install Docker

Minikube requires a driver. Docker is the simplest option.

#### 1a. Windows

- **Requirements:** Windows 10 or Windows 11, WSL2 enabled, virtualization enabled in BIOS
- **Install:** [Docker Desktop Download](https://www.docker.com/products/docker-desktop/)
- **Verify:** run `docker version` in PowerShell

> **Note:** Administrator rights are required; a reboot is often needed.
> For WSL2 issues run: `wsl --install`

#### 1b. Linux (Ubuntu/Debian)

```bash
sudo apt update
sudo apt install docker.io -y
sudo systemctl enable docker
sudo systemctl start docker
sudo usermod -aG docker $USER   # log out and back in afterwards
```

**Verify:**
```bash
docker version
```

#### 1c. macOS

- **Install:** [Docker Desktop Download](https://www.docker.com/products/docker-desktop/)

**Verify:**
```bash
docker version
```

---

### Step 2 — Install kubectl

kubectl is the command-line tool for Kubernetes.

#### 2a. Windows

```powershell
# Chocolatey (Administrator PowerShell):
choco install kubernetes-cli -y

# Winget:
winget install Kubernetes.kubectl
```

#### 2b. Linux

```bash
curl -LO "https://dl.k8s.io/release/$(curl -L -s \
  https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/
```

#### 2c. macOS

```bash
brew install kubectl
```

**Verify (all OS):**
```bash
kubectl version --client
```

---

### Step 3 — Install Minikube

Minikube creates a local Kubernetes cluster.

#### 3a. Windows

```powershell
# Chocolatey:
choco install minikube -y

# Winget:
winget install Kubernetes.minikube
```

#### 3b. Linux

```bash
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube
```

#### 3c. macOS

```bash
brew install minikube
```

**Verify (all OS):**
```bash
minikube version
```

---

## Part 2 — Start the cluster

Make sure Docker is running, then start Minikube:

```bash
minikube start --driver=docker
```

Expected output:

```
😄  minikube v1.xx
✨  Using the docker driver
🚀  Starting control plane node
✅  Done! kubectl is now configured to use "minikube" cluster
```

Minikube automatically writes a **kubeconfig file** so kubectl knows where to find the cluster:

- **Windows:** `C:\Users\<User>\.kube\config`
- **Linux/macOS:** `~/.kube/config`

Verify the active context:

```bash
kubectl config current-context
```

The output should be `minikube`.

---

## Part 3 — Explore the cluster

### 1 — Check cluster connection

```bash
kubectl cluster-info
```

Expected output:

```
Kubernetes control plane is running at https://127.0.0.1:PORT
CoreDNS is running at https://127.0.0.1:PORT/api/v1/namespaces/...
```

### 2 — List Nodes

```bash
kubectl get nodes
```

Expected output:

```
NAME       STATUS   ROLES           AGE   VERSION
minikube   Ready    control-plane   5m    v1.33.x
```

### 3 — List all Pods

```bash
kubectl get pods --all-namespaces
# Shorthand:
kubectl get pods -A
```

Expected output:

```
NAMESPACE     NAME                               READY   STATUS    RESTARTS
kube-system   coredns-xxxxx                      1/1     Running   0
kube-system   etcd-minikube                      1/1     Running   0
kube-system   kube-apiserver-minikube            1/1     Running   0
kube-system   kube-controller-manager-minikube   1/1     Running   0
kube-system   kube-scheduler-minikube            1/1     Running   0
```

> These system pods exist in a "fresh" cluster because they form the Kubernetes
> control plane itself (API server, scheduler, etcd, DNS).

### 4 — List Namespaces

```bash
kubectl get namespaces
```

Expected output:

```
NAME              STATUS   AGE
default           Active   10m
kube-node-lease   Active   10m
kube-public       Active   10m
kube-system       Active   10m
```

---

## Part 4 — Key concepts

### Node

A Node is a physical machine (bare-metal) or virtual machine (VM) within a Kubernetes cluster.

- **Examples:** AWS EC2 instance, OpenStack VM, local physical server, or — in this lab — the environment created by Minikube.
- **Role:** Nodes provide the compute, storage, and network resources needed to run containers inside Pods.

### Pod

A Pod is the smallest deployable unit in Kubernetes.

- It contains one or more containers (typically Docker containers) that share storage volumes and network resources (e.g. a single IP address).
- Containers within a Pod are always co-located on the same Node and run in the same execution context.

### Namespace

Namespaces provide logical isolation of resources within a single physical Kubernetes cluster.

- **Benefits:** They prevent name conflicts, improve visibility, and allow resource quotas and access controls (RBAC) at the team level.
- **Typical use cases:** Separate environments (`dev`, `test`, `stage`, `prod`) or team-based separation (`team-frontend`, `team-backend`).

---

## Diagnostics

```bash
# Check Minikube status
minikube status

# View detailed node information
kubectl describe node minikube

# View logs of a specific pod
kubectl logs <pod-name> -n kube-system

# Describe a pod for event details
kubectl describe pod <pod-name> -n kube-system

# Check kubectl configuration
kubectl config view
```

---

## Tear down

```bash
minikube stop     # stop the cluster (preserves state)
minikube delete   # delete the cluster entirely
```

---

## Variables reference

| Variable           | Default         | Description                                     |
|--------------------|-----------------|--------------------------------------------------|
| `--driver`         | `docker`        | Minikube driver (docker, virtualbox, hyperv)     |
| `--cpus`           | `2`             | Number of CPUs allocated to the cluster          |
| `--memory`         | `2200mb`        | Memory allocated to the cluster                  |
| `--kubernetes-version` | latest      | Kubernetes version to use                        |
| `--nodes`          | `1`             | Number of nodes in the cluster                   |

---

## File structure

```
exercises/exercise6-kubernetes/
├── README.md          # This file
└── aufgabe6_kubernetes.tex # Exercise sheet with tasks and theory questions
```