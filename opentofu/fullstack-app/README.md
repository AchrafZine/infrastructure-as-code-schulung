# Fullstack App — AWS Deployment with OpenTofu

This OpenTofu configuration provisions an **AWS EC2 instance** and deploys the
`simple-fullstack-app` on it in a fully automated way — including generating the
SSH key pair automatically.

The app is a task-management application made of three Docker containers:

| Container  | Technology          | Role                                       |
|------------|---------------------|--------------------------------------------|
| `frontend` | Angular 17 + nginx  | Serves the UI; proxies `/api/` to backend  |
| `backend`  | Node.js + Express   | REST API on port 3000                      |
| `database` | PostgreSQL 15       | Persists tasks in a named Docker volume    |

---

## Architecture overview

```
Local machine (you)
┌──────────────────────────────────────┐
│  opentofu/fullstack-app/             │
│  ├── main.tf  (this configuration)   │
│  └── fullstack-app-key.pem  ◄── auto-generated private key
└──────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Creates security group, EC2, EIP
          │  2. Generates SSH key pair
          │  3. Copies /home/junior/simple-fullstack-app → EC2
          │  4. Runs docker compose up --build
          ▼

Internet  ──►  :8080
               ┌──────────────────────────────────────────┐
               │  EC2 instance (Ubuntu 22.04 LTS)          │
               │  Elastic IP (static)                      │
               │                                           │
               │  Docker network: app-network              │
               │  ┌──────────┐   proxy /api/               │
               │  │ frontend │──────────────►              │
               │  │ nginx:80 │         ┌──────────┐        │
               │  └──────────┘         │ backend  │        │
               │  host port: 8080      │  :3000   │        │
               │                       └────┬─────┘        │
               │                            │              │
               │                       ┌────▼─────┐        │
               │                       │ database │        │
               │                       │  :5432   │        │
               │                       └──────────┘        │
               └──────────────────────────────────────────┘
```

### AWS resources created

| Resource             | Name                    | Purpose                             |
|----------------------|-------------------------|-------------------------------------|
| `aws_key_pair`       | `<instance_name>-key`   | Auto-generated SSH key (EC2 use)    |
| `aws_security_group` | `<instance_name>-sg`    | Firewall: opens ports 22, 80, 8080  |
| `aws_instance`       | `<instance_name>`       | Ubuntu 22.04 EC2 instance           |
| `aws_eip`            | `<instance_name>-eip`   | Static public IP (survives reboots) |

> The **AMI** is automatically selected — OpenTofu queries AWS for the latest
> Ubuntu 22.04 LTS image in the chosen region; no manual AMI lookup needed.
>
> The **SSH key pair** is generated automatically by OpenTofu (RSA 4096-bit).
> The private key is saved as `<instance_name>-key.pem` in this directory.

---

## Prerequisites

1. **OpenTofu** installed → https://opentofu.org/docs/intro/install/
2. **AWS credentials** configured (EC2 full access required):
   ```bash
   aws configure
   # or export environment variables:
   export AWS_ACCESS_KEY_ID="..."
   export AWS_SECRET_ACCESS_KEY="..."
   export AWS_DEFAULT_REGION="us-east-1"
   ```
3. **The app source** available locally at `/home/junior/simple-fullstack-app`
   (already the case if you cloned the project — this is the default path).

That's it — **no manual SSH key creation needed**.

---

## Quick start

### 1 — Configure your variables

```bash
cd opentofu/fullstack-app
cp terraform.tfvars.example terraform.tfvars
```

The defaults in `terraform.tfvars.example` work out-of-the-box for the standard
project layout. You only need to edit the file if you want to change the AWS
region, instance size, or app source path.

```hcl
aws_region      = "us-east-1"
instance_type   = "t3.small"      # 2 GB RAM — recommended minimum
instance_name   = "fullstack-app"
environment     = "production"
app_source_path = ""              # empty = use ../../simple-fullstack-app
git_repo_url    = ""              # empty = deploy from local machine
```

### 2 — Initialize OpenTofu

Downloads the required providers (AWS, TLS, local, null):

```bash
tofu init
```

### 3 — Preview the changes

```bash
tofu plan
```

No changes are applied yet — just a preview of what will be created.

### 4 — Deploy

```bash
tofu apply
```

Type `yes` when prompted. OpenTofu will:

1. Generate an RSA 4096-bit key pair and save `fullstack-app-key.pem` locally
2. Register the public key in AWS
3. Create the security group
4. Launch the EC2 instance (Ubuntu 22.04 + Docker installed via user_data)
5. Assign the Elastic IP
6. **SSH into the instance**, wait for Docker, copy your app files, and run
   `docker compose up -d --build`

Total time: **~5–10 minutes** (most of it is the Angular Docker image build).

### 5 — Open the app

OpenTofu prints the outputs at the end of apply:

```
app_url          = "http://3.94.x.x:8080"
ssh_command      = "ssh -i ./fullstack-app-key.pem ubuntu@3.94.x.x"
private_key_path = "/home/junior/opentofu/fullstack-app/fullstack-app-key.pem"
```

Open `app_url` in your browser — the Angular task manager should be running.

Re-print outputs any time with:
```bash
tofu output
```

---

## App source options

### Option A — Deploy from local machine (default)

By default, OpenTofu copies `../../simple-fullstack-app` (i.e.
`/home/junior/simple-fullstack-app`) to the instance using an SSH file
provisioner and then runs `docker compose up -d --build`.

To use a different local path set `app_source_path` in `terraform.tfvars`:
```hcl
app_source_path = "/path/to/your/app"
```

### Option B — Deploy from a Git repository

Set `git_repo_url` to a non-empty HTTPS URL:
```hcl
git_repo_url = "https://github.com/your-username/simple-fullstack-app.git"
```

The instance will `git clone` the repository and run `docker compose up -d --build`.
`app_source_path` is ignored when `git_repo_url` is set.

---

## SSH access

The private key is saved automatically at:
```
opentofu/fullstack-app/<instance_name>-key.pem
```

Connect with:
```bash
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip>
```

Or use the ready-made command from `tofu output ssh_command`.

---

## Running specific services

By default `docker compose up` starts all three services (`database`, `backend`,
`frontend`). You can start, stop, rebuild, or interact with any subset.

### Start only one service (and its dependencies)

Docker Compose respects the `depends_on` relationships defined in
`docker-compose.yml`:

```bash
# Start only the database
sudo docker compose up -d database

# Start the backend — automatically starts the database first (depends_on)
sudo docker compose up -d backend

# Start the frontend — starts backend + database in the correct order
sudo docker compose up -d frontend
```

> **Note:** The `--no-deps` flag lets you start a service without its dependencies
> if they are already running:
> ```bash
> sudo docker compose up -d --no-deps backend
> ```

### Build and (re)start a single service

After changing source code for one service, rebuild only that image:

```bash
# Rebuild and restart only the backend
sudo docker compose up -d --build backend

# Rebuild and restart only the frontend (Angular build can take ~3 min)
sudo docker compose up -d --build frontend
```

### Stop a specific service (without touching the others)

```bash
sudo docker compose stop backend
sudo docker compose stop frontend
sudo docker compose stop database
```

### Remove a specific service container (keep others running)

```bash
sudo docker compose rm -f backend      # stop + remove the backend container
sudo docker compose up -d backend      # bring it back up
```

### Run a one-off command inside a service container

Useful for debugging or running database migrations:

```bash
# Open a shell inside the backend container
sudo docker compose exec backend sh

# Open a psql session in the database container
sudo docker compose exec database psql -U user -d taskdb

# Run a single command without entering the container
sudo docker compose exec backend node -e "console.log('hello from backend')"
```

### Scale — run multiple replicas of a stateless service

The frontend (nginx) and backend (Node.js) are stateless and can be scaled
horizontally. **Do not scale the database** — PostgreSQL is not designed for
multi-instance Docker Compose setups without extra configuration.

```bash
# Run 3 backend instances (load balanced by Docker's internal DNS)
sudo docker compose up -d --scale backend=3

# Scale back to 1
sudo docker compose up -d --scale backend=1
```

---

## Useful commands (once SSH'd into the instance)

```bash
# Check running containers
sudo docker compose ps

# Follow logs from all containers
sudo docker compose logs -f

# Follow logs from a specific container
sudo docker compose logs -f backend
sudo docker compose logs -f frontend
sudo docker compose logs -f database

# Restart a single service
sudo docker compose restart backend

# Stop all services
sudo docker compose down

# Stop and delete the database volume (⚠ erases all data)
sudo docker compose down -v

# Redeploy after a code change
sudo docker compose up -d --build
```

---

## Monitor the first-boot setup

The Docker installation log is at `/var/log/user-data.log` on the instance:

```bash
# Print the full log
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip> 'sudo cat /var/log/user-data.log'

# Stream it in real time
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip> 'sudo tail -f /var/log/user-data.log'
```

Successful completion looks like:
```
=== Docker installation complete at <date> ===
```

---

## Variables reference

| Variable          | Default          | Description                                           |
|-------------------|------------------|-------------------------------------------------------|
| `aws_region`      | `us-east-1`      | AWS region for all resources                          |
| `instance_type`   | `t3.small`       | EC2 instance type (2 GB RAM recommended)              |
| `instance_name`   | `fullstack-app`  | Name tag for the instance and all related resources   |
| `environment`     | `production`     | Environment tag                                       |
| `app_source_path` | `""`             | Local app path (empty = use default sibling directory)|
| `git_repo_url`    | `""`             | Git URL (empty = copy from local machine)             |

> **Instance type note:** `t2.micro` (free tier, 1 GB RAM) may run out of memory
> while building the Angular Docker image. Use `t3.small` (2 GB) or above.

---

## Network / ports summary

| Port | Protocol | Source    | Purpose                                      |
|------|----------|-----------|----------------------------------------------|
| 22   | TCP      | 0.0.0.0/0 | SSH — used by OpenTofu provisioners and you  |
| 80   | TCP      | 0.0.0.0/0 | Standard HTTP (reserved for future use)      |
| 8080 | TCP      | 0.0.0.0/0 | Angular frontend (Docker Compose default)    |

> Port **3000** (backend) and **5432** (PostgreSQL) are only reachable inside the
> Docker bridge network — they are **never exposed** to the internet.

---

## Tear down

```bash
tofu destroy
```

This will terminate the EC2 instance, release the Elastic IP, delete the security
group, and remove the key pair from AWS. The `<instance_name>-key.pem` file on
your local machine is also deleted.

> ⚠ All PostgreSQL data stored in the Docker volume on the instance will be lost.

---

## File structure

```
opentofu/fullstack-app/
├── main.tf                    # Providers, key pair, AMI lookup, SG, EC2, EIP, provisioners
├── variables.tf               # All input variables with descriptions and defaults
├── outputs.tf                 # Key outputs: IP, app URL, SSH command, key path
├── terraform.tfvars.example   # Template — copy to terraform.tfvars and edit
└── README.md                  # This file
```
