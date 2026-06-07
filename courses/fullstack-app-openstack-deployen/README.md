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

Browser  ──►  http://172.17.7.10:8080
               ┌──────────────────────────────────────────┐
               │  OpenStack instance (Ubuntu 22.04 LTS)    │
               │  Floating IP: 172.24.4.x (internal only)  │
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

> **Note on URLs:**
> - `http://172.17.7.10:8080` — reachable from any machine on the university network (use this in your browser)
> - `http://172.24.4.x:8080` — the OpenStack floating IP, only reachable via `curl` from the DevStack host itself

---

## Part 1 — Prerequisites: everything to do before `tofu init`

This section is for anyone setting up the environment from scratch on a fresh machine.

> **⚠ Ubuntu version requirement:** DevStack only supports **Ubuntu 22.04 (Jammy)** or **Ubuntu 24.04 (Noble)**. Ubuntu 26.04 is NOT supported.
> Check your version with `lsb_release -c -s`. If you see `resolute`, you must either:
> - Reinstall with Ubuntu 24.04, or
> - Force it with `FORCE=yes ./stack.sh` (may break due to Python 3.14 / dependency mismatches)
>
> **Start with Ubuntu 24.04 LTS Server for the smoothest experience.**

### Step 1 — Uninstall any previous OpenStack / DevStack installation

If DevStack was previously installed, remove it cleanly before reinstalling.

#### 1a. Run the DevStack uninstallers (if `/opt/stack/devstack` still exists)

```bash
cd /opt/stack/devstack
sudo ./unstack.sh
sudo ./clean.sh
```

#### 1b. Stop and remove systemd units

```bash
sudo systemctl stop 'devstack@*' 2>/dev/null || true
sudo systemctl disable 'devstack@*' 2>/dev/null || true
sudo systemctl reset-failed
sudo rm -f /etc/systemd/system/devstack@*.service
sudo rm -f /etc/systemd/system/devstack-*.service
sudo systemctl daemon-reload
```

#### 1c. Delete source, config, and log directories

```bash
sudo rm -rf /opt/stack
sudo rm -rf /etc/nova /etc/neutron /etc/keystone /etc/cinder \
            /etc/glance /etc/heat /etc/placement \
            /var/log/nova /var/log/neutron /var/log/keystone
```

#### 1d. Remove the stack user

```bash
sudo userdel -r stack 2>/dev/null || true
```

#### 1e. Remove leftover OpenStack apt packages

```bash
dpkg -l | grep -iE "nova|neutron|keystone|glance|cinder|openstack|oslo" | awk '{print $2}' | \
  xargs sudo apt purge -y 2>/dev/null || true
sudo apt autoremove -y
```

#### 1f. Verify nothing remains

```bash
systemctl list-units | grep -i devstack    # should return nothing
dpkg -l | grep -iE "openstack|nova|neutron|keystone|glance|cinder|oslo"  # should return nothing
which nova neutron keystone glance cinder 2>/dev/null  # should return nothing
```

---

### Step 2 — Install DevStack

#### 2a. Create the stack user

```bash
sudo useradd -s /bin/bash -d /opt/stack -m stack
sudo chmod +x /opt/stack
echo "stack ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/stack
```

#### 2b. Switch to the stack user and clone DevStack

```bash
sudo -u stack -i
git clone https://opendev.org/openstack/devstack
cd devstack
```

#### 2c. Create `local.conf`

First, find your machine's primary IP and network interface. Run:

```bash
ip route | grep default
```

Example output — what each field means:
```
default via 10.0.2.2 dev enp0s3 proto dhcp src 10.0.2.15 metric 100
                 │           │              │
                 │           └── INTERFACE   └── YOUR_IP (use this for HOST_IP)
                 └── gateway (ignore)
```

Now extract those two values automatically and write `local.conf`:

```bash
HOST_IP=$(ip route get 1.1.1.1 | grep -oP 'src \K[\d.]+')
IFACE=$(ip route | grep default | awk '{print $5}')

echo "HOST_IP=$HOST_IP"        # e.g. 10.0.2.15 or 172.17.7.10
echo "INTERFACE=$IFACE"        # e.g. enp0s3 or eth0

cat > local.conf << EOF
[[local|localrc]]
HOST_IP=${HOST_IP}
ADMIN_PASSWORD=secret
DATABASE_PASSWORD=secret
RABBIT_PASSWORD=secret
SERVICE_PASSWORD=secret
PUBLIC_INTERFACE=${IFACE}
disable_service tempest
EOF

# Verify it looks correct:
cat local.conf
```

> **VirtualBox / NAT:** Your IP will likely be `10.0.2.15` and interface `enp0s3`. This is normal.  
> **Dedicated server / university lab machine:** Your IP might be `172.17.x.x` or similar.

#### 2d. **PRE-FLIGHT CHECK — Verify internet / DNS**
DevStack downloads many packages and git repositories. Without working DNS, `./stack.sh` will fail.

```bash
# Test DNS resolution — must succeed
ping -c 1 github.com
# Or:
nslookup github.com

# Test git cloning — must succeed
git ls-remote https://opendev.org/openstack/devstack HEAD
```

> **If DNS fails ("Temporary failure in name resolution"):**
>
> **VirtualBox / NAT network:** The VM's `/etc/resolv.conf` may point to a non-working DNS.
> 1. Check your current DNS: `cat /etc/resolv.conf`
> 2. Temporarily set a working DNS: `sudo bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf'`
> 3. Re-test: `ping -c 1 github.com`
> 4. If it works, make the DNS permanent by editing `/etc/systemd/resolved.conf` or your netplan config.
>
> **University / restricted network:** Some networks block GitHub or limit DNS. Try:
> 1. `ping 8.8.8.8` — if this works but `ping github.com` fails, it's purely DNS.
> 2. If `ping 8.8.8.8` also fails, there's no internet route — check your network configuration.
> 3. If behind a proxy, export `http_proxy`/`https_proxy` before running `./stack.sh`.

#### 2e. Run the installer

```bash
./stack.sh
```

This takes 30–60 minutes. A successful run ends with output similar to:

```
Horizon is now available at http://172.17.7.10/dashboard
Keystone is serving at http://172.17.7.10/identity/
The default users are: admin and demo
The password: secret
stack.sh completed in XXXX seconds.
```

---

### Step 3 — Upload the Ubuntu 22.04 image

DevStack ships only a small CirrOS test image. The app requires Ubuntu 22.04.
Run these commands as the `stack` user:

```bash
source /opt/stack/devstack/openrc admin admin

wget https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img

openstack image create "Ubuntu-22.04" \
  --file jammy-server-cloudimg-amd64.img \
  --disk-format qcow2 \
  --container-format bare \
  --public

# Confirm it is active before continuing
openstack image list -c ID -c Name -c Status
```

Wait until the status column shows `active`.

---

### Step 4 — Collect the UUIDs for `terraform.tfvars`

```bash
source /opt/stack/devstack/openrc demo demo

# Private network UUID → private_network_id
openstack network list --internal -c ID -c Name

# Ubuntu image UUID → image_id
openstack image list -c ID -c Name -c Status

# Confirm m1.small exists → flavor_name
openstack flavor list -c Name -c RAM -c Disk

# Confirm the public external network exists (required for floating IPs)
openstack network list --external -c ID -c Name
openstack router list
```

Note down the UUIDs — you will need them in the next step.

---

### Step 5 — Grant your user access to OpenStack

Switch back to your regular user (e.g. `junior`) and set up OpenStack CLI access:

```bash
exit   # leave the stack user session

# Add openrc sourcing to your shell profile
echo "source /opt/stack/devstack/openrc demo demo" >> ~/.bashrc
source ~/.bashrc

# Verify your user can authenticate
openstack token issue
```

A successful response shows a token ID, project ID, and expiry time. If you see
`Missing value auth-url required`, the `source` command did not run — check your
`~/.bashrc` and re-run `source ~/.bashrc`.

---

### Step 6 — Install OpenTofu

```bash
curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb
tofu version
```

---

### Step 7 — Update `terraform.tfvars`

Open `terraform.tfvars` and update these two values with the UUIDs from Step 4:

```hcl
private_network_id = "<UUID of the 'private' network from openstack network list>"
image_id           = "<UUID of Ubuntu-22.04 from openstack image list>"
```

All other values should already be correct for a standard DevStack installation:

```hcl
auth_url             = "http://172.17.7.10/identity"
os_username          = "demo"
os_password          = "secret"
os_project_name      = "demo"
os_user_domain_id    = "default"
os_project_domain_id = "default"
os_region_name       = "RegionOne"
floating_ip_pool     = "public"
flavor_name          = "m1.small"
instance_name        = "fullstack-app"
compose_services     = ""
```

You are now ready to deploy.

---

## Part 2 — Deploy with OpenTofu

### 1 — Initialize OpenTofu

Downloads the OpenStack, local and null providers:

```bash
tofu init
```

### 2 — Preview the changes

```bash
tofu plan
```

No changes are applied yet — just a preview of what will be created.

### 3 — Deploy

```bash
tofu apply
```

Type `yes` when prompted (or use `-auto-approve`). OpenTofu will:

1. Create the security group and its 4 rules (SSH, HTTP, 8080, ICMP)
2. Generate a key pair (OpenStack stores the public key; private key saved locally)
3. Create the network port (with security group attached)
4. Allocate and associate a floating IP
5. Launch the Ubuntu 22.04 instance
6. SSH into the instance, install Docker, copy the app files, and run `docker compose up -d --build`

Total time: **~30 minutes** (most of it is pulling images and the Angular Docker build).

### 4 — Open the app

OpenTofu prints the outputs at the end:

```
app_url          = "http://172.17.7.10:8080"
ssh_command      = "ssh -i ./fullstack-app-key.pem ubuntu@172.24.4.x"
private_key_path = "./fullstack-app-key.pem"
```

Open `app_url` in your browser. Re-print outputs any time:
```bash
tofu output
```

---

## Part 3 — No need to source openrc for OpenTofu

**You do NOT need to run `source openrc`** before running OpenTofu. All credentials
are read directly from `terraform.tfvars` via the `provider "openstack"` block in
`main.tf`. The `source openrc` command only sets shell environment variables for
the `openstack` CLI — it has no effect on OpenTofu.

---

## OpenStack resources created

| Resource                                  | Name                        | Purpose                                    |
|-------------------------------------------|-----------------------------|--------------------------------------------|
| `openstack_networking_secgroup_v2`        | `<instance_name>-sg`        | Firewall group                             |
| `openstack_networking_secgroup_rule_v2`   | ssh, http, app_port, icmp   | Opens ports 22, 80, 8080; allows ICMP      |
| `openstack_compute_keypair_v2`            | `<instance_name>-key`       | Auto-generated SSH key pair                |
| `openstack_networking_port_v2`            | `<instance_name>-port`      | Virtual NIC with SG applied at port level  |
| `openstack_networking_floatingip_v2`      | —                           | Static IP associated to the port           |
| `openstack_compute_instance_v2`           | `<instance_name>`           | Ubuntu 22.04 compute instance              |

---

## App source options

### Option A — Deploy from local machine (default)

OpenTofu copies `../../simple-fullstack-app` to the instance using an SSH file
provisioner, then runs `docker compose up -d --build`.

To use a different local path:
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

```hcl
compose_services = ""                          # all services (default)
compose_services = "database"                  # database only
compose_services = "database backend"          # API stack, no frontend
compose_services = "database backend frontend" # explicit full stack
```

---

## SSH access

```bash
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip>
```

> If you re-create the instance the SSH host key changes.
> Clear the old entry first: `ssh-keygen -R <floating_ip>`

---

## Useful commands on the instance

```bash
# Check running containers
sudo docker compose ps

# Follow all logs
sudo docker compose logs -f

# Follow logs for one service
sudo docker compose logs -f backend

# Rebuild and restart after a code change
sudo docker compose up -d --build

# Stop everything
sudo docker compose down

# Stop and wipe the database volume (⚠ deletes all data)
sudo docker compose down -v

# Open a shell in a container
sudo docker compose exec backend sh
sudo docker compose exec database psql -U user -d taskdb
```

---

## Network / ports summary

| Port | Protocol | Source    | Purpose                                      |
|------|----------|-----------|----------------------------------------------|
| 22   | TCP      | 0.0.0.0/0 | SSH — used by OpenTofu provisioners and you  |
| 80   | TCP      | 0.0.0.0/0 | Standard HTTP (reserved for future use)      |
| 8080 | TCP      | 0.0.0.0/0 | Angular frontend (Docker Compose default)    |
| ICMP | —        | 0.0.0.0/0 | Ping / connectivity testing                  |

Port **3000** (backend) and **5432** (PostgreSQL) are only reachable inside the
Docker bridge network and are never exposed publicly.

---

## Tear down

```bash
tofu destroy
```

Removes all OpenStack resources: instance, floating IP, port, security group,
and key pair. The `<instance_name>-key.pem` file on your local machine is also deleted.

> ⚠ All PostgreSQL data stored in the Docker volume on the instance will be lost.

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