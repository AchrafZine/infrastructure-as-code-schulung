# Fullstack App — OpenStack Deployment with OpenTofu

This OpenTofu configuration provisions an **OpenStack instance** and deploys the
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
┌──────────────────────────────────────────┐
│  opentofu-openstack/fullstack-app/       │
│  ├── main.tf  (this configuration)       │
│  └── fullstack-app-key.pem  ◄── auto-generated private key
└──────────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Creates security group + rules, port, floating IP, instance
          │  2. OpenStack generates SSH key pair
          │  3. Copies ../../simple-fullstack-app → instance
          │  4. Runs docker compose up --build
          ▼

Internet  ──►  :8080
               ┌──────────────────────────────────────────┐
               │  OpenStack instance (Ubuntu 22.04 LTS)    │
               │  Floating IP (static public address)      │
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

### OpenStack resources created

| Resource                          | Name                        | Purpose                                    |
|-----------------------------------|-----------------------------|--------------------------------------------|
| `openstack_networking_secgroup_v2`| `<instance_name>-sg`        | Firewall group                             |
| `openstack_networking_secgroup_rule_v2` | ssh, http, app_port, icmp | Opens ports 22, 80, 8080; allows ICMP   |
| `openstack_compute_keypair_v2`    | `<instance_name>-key`       | Auto-generated SSH key pair                |
| `openstack_networking_port_v2`    | `<instance_name>-port`      | Virtual NIC with SG applied at port level  |
| `openstack_networking_floatingip_v2` | —                        | Static public IP associated to the port    |
| `openstack_compute_instance_v2`   | `<instance_name>`           | Ubuntu 22.04 compute instance              |

> **Key pair:** OpenStack generates the RSA key pair server-side and returns the
> private key. It is saved as `<instance_name>-key.pem` in this directory.
>
> **Security groups** are applied at the **port** level (not the instance level)
> — this is the recommended pattern for the OpenStack provider v3.

---

## No need to source openrc

**You do NOT need to run `source /opt/stack/data/devstack/openrc`** before
running OpenTofu. All credentials are set directly in `terraform.tfvars`:

```hcl
auth_url             = "http://172.17.7.10/identity"
os_username          = "demo"
os_password          = "secret"
os_project_name      = "demo"
os_user_domain_id    = "default"
os_project_domain_id = "default"
os_region_name       = "RegionOne"
```

OpenTofu reads these via the `provider "openstack"` block in `main.tf`. The
`source openrc` command only sets shell environment variables used by the
`openstack` CLI — it has no effect on OpenTofu.

### OpenStack CLI without sourcing openrc

A `clouds.yaml` has been created at `~/.config/openstack/clouds.yaml` with the
`devstack` profile. Use it like this:

```bash
# Single command
openstack --os-cloud devstack network list
openstack --os-cloud devstack image list
openstack --os-cloud devstack flavor list

# Or set the default cloud for your session (no --os-cloud flag needed)
export OS_CLOUD=devstack
openstack network list

# Make it permanent
echo 'export OS_CLOUD=devstack' >> ~/.bashrc
```

---

## What was fixed (DNS + Docker installation)

Previous runs got stuck for 45+ minutes because:

1. **DNS failure** — Ubuntu 22.04 ships `systemd-resolved` which creates
   `/etc/resolv.conf` as a **symlink** to a loopback stub (`127.0.0.53`).
   Simply writing `nameserver 8.8.8.8` into it wrote into the symlink target
   and got overwritten on the next write. Result: `ping: google.com: Temporary
   failure in name resolution`.

2. **`set -euo pipefail`** — The old user_data script used strict error mode.
   When a DNS test (`nslookup`, `ping`) failed, the entire script aborted
   **before** creating the `/tmp/cloud-init-complete` marker file. The
   provisioner then waited forever for a file that would never appear.

3. **Docker packages not found** — Because DNS failed, `apt-get update` could
   not reach the Docker repository, so `docker-ce`, `docker-ce-cli`, etc. were
   never added to the package index.

### How it is fixed now

- `systemd-resolved` is **stopped and disabled** first, and the symlink is
  deleted so a real `/etc/resolv.conf` can be written.
- The VM's **default gateway** (the OpenStack router, which runs `dnsmasq`) is
  detected dynamically and written as the primary nameserver. Public DNS
  (`8.8.8.8`, `8.8.4.4`, `1.1.1.1`) are added as fallbacks.
- `set -euo pipefail` is **removed** from user_data. DNS test commands use
  `|| echo WARN` so a test failure is logged but does not abort the script.
- The script **always** creates `/tmp/cloud-init-complete` at the end (even if
  a non-critical step fails).
- The provisioner uses `sudo cloud-init status --wait` (cloud-init's own wait
  command) **plus** the marker-file check as a belt-and-suspenders approach.
- An **apt lock wait loop** prevents races with `unattended-upgrades` that holds
  the apt lock during the first minutes of a new instance.

---

## Prerequisites

1. **OpenTofu** installed:
   ```bash
   curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb
   tofu version
   ```

2. **OpenStack environment reachable** — confirm the Keystone API responds:
   ```bash
   curl -s http://172.17.7.10/identity
   ```
   You should get a JSON response. If not, verify that DevStack is running
   (`ssh stud@172.17.7.10`).

3. **The app source** available locally at
   `infrastructure-as-code-schulung/simple-fullstack-app`
   (already the case in the standard project layout — this is the default path).

That's it — **no `source openrc`, no manual key creation needed**.

---

## Find your OpenStack IDs

```bash
# With clouds.yaml (recommended — no sourcing needed)
export OS_CLOUD=devstack

openstack network list          # copy the UUID of your private network
openstack image list            # copy the UUID of your Ubuntu 22.04 image
openstack flavor list           # choose one with at least 2 GB RAM

# Or via SSH to the OpenStack host
ssh stud@172.17.7.10
source /opt/stack/data/devstack/openrc
openstack network list
```

---

## Quick start

### 1 — Configure your variables

The `terraform.tfvars` file is already created with the correct defaults:

```bash
cd infrastructure-as-code-schulung/opentofu-openstack/fullstack-app
# terraform.tfvars already exists — edit only if your IDs differ
```

If you need to customise, edit `terraform.tfvars`:

```hcl
auth_url             = "http://172.17.7.10/identity"
os_username          = "demo"
os_password          = "secret"
os_project_name      = "demo"
os_user_domain_id    = "default"
os_project_domain_id = "default"
os_region_name       = "RegionOne"
private_network_id   = "14af0ead-ae4d-4265-a82c-d4240dda3959"
image_id             = "c493d030-56c8-4626-9067-895338dab982"
flavor_name          = "m1.small"
instance_name        = "fullstack-app"
compose_services     = ""   # empty = start all services
```

### 2 — Initialize OpenTofu

Downloads the OpenStack, local and null providers:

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

Type `yes` when prompted (or use `-auto-approve`). OpenTofu will:

1. Create the security group and its 4 rules (SSH, HTTP, 8080, ICMP)
2. Generate a key pair (OpenStack stores the public key; private key saved locally)
3. Create the network port (with security group attached)
4. Allocate and associate a floating IP
5. Launch the Ubuntu 22.04 instance (Docker installed via user_data)
6. **SSH into the instance**, wait for Docker, copy your app files, and run
   `docker compose up -d --build`

Total time: **~8–12 minutes** (most of it is the Angular Docker image build).

### 5 — Open the app

OpenTofu prints the outputs at the end of apply:

```
app_url          = "http://172.24.4.x:8080"
ssh_command      = "ssh -i ./fullstack-app-key.pem ubuntu@172.24.4.x"
private_key_path = "./fullstack-app-key.pem"
```

Open `app_url` in your browser — the Angular task manager should be running.

Re-print outputs any time with:
```bash
tofu output
```

---

## Differences from the AWS version

| Feature            | AWS (`opentofu/fullstack-app`)      | OpenStack (this module)                       |
|--------------------|-------------------------------------|-----------------------------------------------|
| Key pair           | `tls_private_key` + `aws_key_pair`  | `openstack_compute_keypair_v2` (server-side)  |
| Public IP          | Elastic IP (`aws_eip`)              | Floating IP (`openstack_networking_floatingip_v2`) |
| Image selection    | Auto-query via `data "aws_ami"`     | Manual `image_id` (Glance UUID)               |
| Instance size      | `instance_type` (e.g. `t3.small`)  | `flavor_name` (e.g. `m1.small`)               |
| Security group     | Inline rules in one resource        | Separate rule resources per port              |
| Setup log path     | `/var/log/user-data.log`            | `/var/log/userdata.log`                       |

The deployment logic (provisioners, `compose_services`, `app_source_path`,
`git_repo_url`) is **identical** between both versions.

---

## App source options

### Option A — Deploy from local machine (default)

By default, OpenTofu copies `../../simple-fullstack-app` to the instance using
an SSH file provisioner and then runs `docker compose up -d --build`.

To use a different local path, set `app_source_path` in `terraform.tfvars`:
```hcl
app_source_path = "/path/to/your/app"
```

### Option B — Deploy from a Git repository

```hcl
git_repo_url = "https://github.com/your-username/simple-fullstack-app.git"
```

The instance will `git clone` the repository and run `docker compose up -d --build`.
`app_source_path` is ignored when `git_repo_url` is set.

---

## Choose which services to start

By default all three services are started. Use `compose_services` to start only
a subset:

```hcl
compose_services = ""                          # all services (default)
compose_services = "database"                  # database only
compose_services = "database backend"          # API stack, no frontend
compose_services = "database backend frontend" # explicit full stack
```

Changing this value and running `tofu apply` will re-trigger the deployment
provisioner automatically.

---

## SSH access

The private key is saved automatically at:
```
opentofu-openstack/fullstack-app/<instance_name>-key.pem
```

Connect with:
```bash
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip>
```

> **Tip:** If you re-create the instance the SSH host key changes.
> Clear the old entry first: `ssh-keygen -R <floating_ip>`

---

## Monitor the first-boot setup

The Docker installation log is at `/var/log/userdata.log` on the instance:

```bash
# Print the full log
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip> 'sudo cat /var/log/userdata.log'

# Stream in real time (useful while the instance is still booting)
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip> 'sudo tail -f /var/log/userdata.log'
```

Successful completion shows:
```
=== [<date>] Docker installation complete ===
```

---

## Running specific services (once SSH'd in)

```bash
# Start only one service (dependencies start automatically)
sudo docker compose up -d database
sudo docker compose up -d backend       # starts database first (depends_on)
sudo docker compose up -d frontend      # starts backend + database

# Rebuild and restart a single service
sudo docker compose up -d --build backend
sudo docker compose up -d --build frontend

# Stop a specific service
sudo docker compose stop backend

# Open a shell inside a container
sudo docker compose exec backend sh
sudo docker compose exec database psql -U user -d taskdb
```

---

## Useful commands (once SSH'd into the instance)

```bash
# Check all running containers
sudo docker compose ps

# Follow logs (all services)
sudo docker compose logs -f

# Follow logs for one service
sudo docker compose logs -f backend

# Restart a service
sudo docker compose restart backend

# Stop everything
sudo docker compose down

# Stop and wipe the database volume (⚠ deletes all data)
sudo docker compose down -v

# Rebuild and redeploy after a code change
sudo docker compose up -d --build
```

---

## Variables reference

| Variable              | Default                        | Description                                           |
|-----------------------|--------------------------------|-------------------------------------------------------|
| `auth_url`            | `http://172.17.7.10/identity`  | Keystone authentication URL                           |
| `os_username`         | `demo`                         | OpenStack username                                    |
| `os_password`         | `secret`                       | OpenStack password *(sensitive)*                      |
| `os_project_name`     | `demo`                         | OpenStack project / tenant name                       |
| `os_user_domain_id`   | `default`                      | Keystone v3 user domain ID                            |
| `os_project_domain_id`| `default`                      | Keystone v3 project domain ID                         |
| `os_region_name`      | `RegionOne`                    | OpenStack region                                      |
| `private_network_id`  | *(DevStack UUID)*              | UUID of the private network for the instance          |
| `floating_ip_pool`    | `public`                       | External network name for floating IP allocation      |
| `image_id`            | *(DevStack Ubuntu 22.04 UUID)* | Glance image UUID to boot from                        |
| `flavor_name`         | `m1.small`                     | Instance flavor (≥ 2 GB RAM recommended)              |
| `instance_name`       | `fullstack-app`                | Name tag for all related resources                    |
| `environment`         | `production`                   | Environment label in instance metadata                |
| `app_source_path`     | `""`                           | Local app path (empty = sibling directory default)    |
| `git_repo_url`        | `""`                           | Git URL (empty = copy from local machine)             |
| `compose_services`    | `""`                           | Services to start (empty = all three)                 |

---

## Network / ports summary

| Port | Protocol | Source    | Purpose                                      |
|------|----------|-----------|----------------------------------------------|
| 22   | TCP      | 0.0.0.0/0 | SSH — used by OpenTofu provisioners and you  |
| 80   | TCP      | 0.0.0.0/0 | Standard HTTP (reserved for future use)      |
| 8080 | TCP      | 0.0.0.0/0 | Angular frontend (Docker Compose default)    |
| ICMP | —        | 0.0.0.0/0 | Ping / connectivity testing                  |

> Port **3000** (backend) and **5432** (PostgreSQL) are only reachable inside the
> Docker bridge network and are **never exposed** publicly.

---

## Tear down

```bash
tofu destroy
```

This removes all OpenStack resources: instance, floating IP, port, security group,
and key pair. The `<instance_name>-key.pem` file on your local machine is also deleted.

> ⚠ All PostgreSQL data stored in the Docker volume on the instance will be lost.

---

## File structure

```
opentofu-openstack/fullstack-app/
├── main.tf                    # Providers, SG, key pair, port, FIP, instance, provisioners
├── variables.tf               # All input variables with descriptions and defaults
├── outputs.tf                 # Key outputs: floating IP, app URL, SSH command, key path
├── terraform.tfvars           # Active configuration (credentials + IDs) — not committed to Git
├── terraform.tfvars.example   # Template — copy to terraform.tfvars and edit
└── README.md                  # This file
```
