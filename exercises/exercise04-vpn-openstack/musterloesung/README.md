# VPN Lab — OpenStack Deployment with OpenTofu

This OpenTofu configuration provisions **two OpenStack instances** and sets up a
Python3 UDP TUN VPN tunnel between them — no WireGuard, no apt-get, no external
packages required.

| Instance   | Role                  | Reachable from               |
|------------|-----------------------|------------------------------|
| Instance 1 | VPN server + web server | Internet (via floating IP) |
| Instance 2 | VPN client + private web server | Only via VPN tunnel (10.10.0.2) |

---

## Architecture overview

```
Your machine / university network
         │
         │  ssh / curl / ping
         ▼
┌─────────────────────────────────┐
│  Instance 1 — VPN SERVER        │
│  Floating IP: 172.24.4.x        │
│  tun0: 10.10.0.1/24             │
│  Web server: port 80 (public)   │
│  VPN listener: UDP 51820        │
└────────────┬────────────────────┘
             │  UDP tunnel (VPN)
             │  10.10.0.0/24
             ▼
┌─────────────────────────────────┐
│  Instance 2 — VPN CLIENT        │
│  No floating IP (private only)  │
│  tun0: 10.10.0.2/24             │
│  Web server: port 80 (private)  │
└─────────────────────────────────┘
```

**What the VPN proves:**
- Instance 2 is unreachable directly from your browser or the internet
- Once the tunnel is up, Instance 1 can `ssh ubuntu@10.10.0.2` and `curl http://10.10.0.2`
- You can also reach Instance 2 from your machine using Instance 1 as a jump host

---

## Part 1 — Prerequisites: everything to do before `tofu init`

### Step 1 — Uninstall any previous OpenStack / DevStack installation

If DevStack was previously installed, remove it cleanly first.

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
systemctl list-units | grep -i devstack
dpkg -l | grep -iE "openstack|nova|neutron|keystone|glance|cinder|oslo"
which nova neutron keystone glance cinder 2>/dev/null
```

All three commands should return nothing.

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

Find your external network interface first:
```bash
ip route | grep default   # note the interface name, e.g. eth0
```

Then create `local.conf`:
```bash
cat > local.conf << 'EOF'
[[local|localrc]]
HOST_IP=172.17.7.10
ADMIN_PASSWORD=secret
DATABASE_PASSWORD=secret
RABBIT_PASSWORD=secret
SERVICE_PASSWORD=secret
PUBLIC_INTERFACE=eth0
disable_service tempest
EOF
```

> Replace `172.17.7.10` with your machine's actual IP and `eth0` with your interface name.

#### 2d. Run the installer

```bash
./stack.sh
```

This takes 30–60 minutes. A successful run ends with:

```
Horizon is now available at http://172.17.7.10/dashboard
Keystone is serving at http://172.17.7.10/identity/
The default users are: admin and demo
The password: secret
stack.sh completed in XXXX seconds.
```

---

### Step 3 — Upload the Ubuntu 22.04 image

DevStack ships only a CirrOS test image. These instances require Ubuntu 22.04.

```bash
source /opt/stack/devstack/openrc admin admin

wget https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img

openstack image create "Ubuntu-22.04" \
  --file jammy-server-cloudimg-amd64.img \
  --disk-format qcow2 \
  --container-format bare \
  --public

# Confirm status is active before continuing
openstack image list -c ID -c Name -c Status
```

> If the image was already uploaded during another module's setup, skip this step —
> just note the existing UUID with `openstack image list`.

---

### Step 4 — Collect the UUIDs for `terraform.tfvars`

```bash
source /opt/stack/devstack/openrc demo demo

# Private network UUID → private_network_id
openstack network list --internal -c ID -c Name

# Ubuntu image UUID → image_id
openstack image list -c ID -c Name -c Status

# Confirm m1.small exists
openstack flavor list -c Name -c RAM -c Disk

# Confirm external network and router exist (required for floating IPs)
openstack network list --external -c ID -c Name
openstack router list
```

---

### Step 5 — Grant your user access to OpenStack

Switch back to your regular user (e.g. `junior`) and set up CLI access:

```bash
exit   # leave the stack user session

# Add openrc sourcing to your shell profile so it loads automatically
echo "source /opt/stack/devstack/openrc demo demo" >> ~/.bashrc
source ~/.bashrc

# Verify your user can authenticate
openstack token issue
```

A successful response shows a token, project ID, and expiry time.

> **Note:** sourcing openrc is only needed to use the `openstack` CLI commands
> (like `openstack network list`). OpenTofu reads credentials directly from
> `terraform.tfvars` and does **not** need openrc to be sourced.

---

### Step 6 — Install OpenTofu

```bash
curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb
tofu version
```

---

### Step 7 — Configure `terraform.tfvars`

Copy the example file and update the two UUIDs:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and set:

```hcl
private_network_id = "<UUID from openstack network list --internal>"
image_id           = "<UUID of Ubuntu-22.04 from openstack image list>"
```

All other values match standard DevStack defaults and should not need changing:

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
key_pair_name        = "vpn-lab-key"
vpn_port             = 51820
```

You are now ready to deploy.

---

## Part 2 — Deploy with OpenTofu

### 1 — Initialize

```bash
tofu init
```

### 2 — Preview

```bash
tofu plan
```

### 3 — Deploy

```bash
tofu apply
```

Type `yes` when prompted. OpenTofu will:

1. Generate an SSH key pair (private key saved as `vpn-lab-key.pem`)
2. Create security groups for server (public) and client (VPN-only)
3. Allocate a floating IP for Instance 1
4. Launch Instance 1 (VPN server + public web server) via `user_data`
5. Launch Instance 2 (VPN client + private web server) via `user_data`
6. The VPN tunnel forms automatically during cloud-init — no manual steps needed

Total time: **~5 minutes** (no Docker build, pure `user_data`).

---

## Part 3 — Verify the lab

OpenTofu prints ready-to-run test commands at the end of `apply`. Re-print them anytime:

```bash
tofu output
```

### Tests that should succeed

```bash
# Test 1 — SSH to Instance 1 from your machine
ssh -i vpn-lab-key.pem ubuntu@<SERVER_FLOATING_IP>

# Test 2 — HTTP to Instance 1 public web server
curl http://<SERVER_FLOATING_IP>

# Test 3 — Ping Instance 1
ping -c 4 <SERVER_FLOATING_IP>
```

### Tests that prove the VPN works (run from INSIDE Instance 1)

```bash
# SSH into Instance 1 first
ssh -i vpn-lab-key.pem ubuntu@<SERVER_FLOATING_IP>

# Then from Instance 1's shell:
ssh ubuntu@10.10.0.2          # SSH to Instance 2 via VPN tunnel
curl http://10.10.0.2         # HTTP to Instance 2 private web server
ping -c 4 10.10.0.2           # Ping Instance 2 via VPN
```

### Jump-host access to Instance 2 (from your machine)

```bash
# SSH directly to Instance 2 via Instance 1 as jump host
ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FLOATING_IP> ubuntu@10.10.0.2

# Read the VPN self-test results written by cloud-init on Instance 2
ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FLOATING_IP> ubuntu@10.10.0.2 \
  'cat /home/ubuntu/vpn_test.txt'
```

### Confirm Instance 2 is NOT reachable directly

```bash
# This must time out — Instance 2 has no floating IP
curl --connect-timeout 5 http://10.10.0.2    # from your machine: FAILS (expected)
```

---

## Part 4 — No need to source openrc for OpenTofu

OpenTofu reads all credentials directly from `terraform.tfvars`:

```hcl
auth_url             = "http://172.17.7.10/identity"
os_username          = "demo"
os_password          = "secret"
os_project_name      = "demo"
os_user_domain_id    = "default"    # required for Keystone v3
os_project_domain_id = "default"    # required for Keystone v3
os_region_name       = "RegionOne"
```

These map directly to the `provider "openstack"` block in `main.tf`. The
`source openrc` command only sets shell environment variables for the
`openstack` CLI — it has no effect on OpenTofu.

**Why `user_domain_id` and `project_domain_id` matter:**
DevStack uses Keystone v3. Without these two fields the provider falls back to
environment variables (`OS_USER_DOMAIN_ID`, `OS_PROJECT_DOMAIN_ID`) set by
sourcing openrc. If openrc has not been sourced, authentication silently fails.
Setting them explicitly in `terraform.tfvars` makes the configuration
self-contained and eliminates any dependency on the shell environment.

---

## Diagnostics

```bash
# Read cloud-init log on Instance 1
ssh -i vpn-lab-key.pem ubuntu@<SERVER_FLOATING_IP> 'sudo cat /var/log/userdata.log'

# Read cloud-init log on Instance 2 via jump host
ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FLOATING_IP> ubuntu@10.10.0.2 \
  'sudo cat /var/log/userdata.log'

# Check VPN service status on Instance 1
ssh -i vpn-lab-key.pem ubuntu@<SERVER_FLOATING_IP> \
  'sudo systemctl status vpn-server.service --no-pager'

# Check VPN service status on Instance 2
ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FLOATING_IP> ubuntu@10.10.0.2 \
  'sudo systemctl status vpn-client.service --no-pager'

# Check tun0 interface on Instance 2
ssh -i vpn-lab-key.pem -J ubuntu@<SERVER_FLOATING_IP> ubuntu@10.10.0.2 \
  'ip addr show tun0'
```

---

## Tear down

```bash
tofu destroy
```

Removes both instances, the floating IP, both ports, both security groups, and
the key pair. The `vpn-lab-key.pem` file on your local machine is also deleted.

---

## Variables reference

| Variable              | Default                       | Description                                      |
|-----------------------|-------------------------------|--------------------------------------------------|
| `auth_url`            | `http://172.17.7.10/identity` | Keystone authentication URL                      |
| `os_username`         | `demo`                        | OpenStack username                               |
| `os_password`         | `secret`                      | OpenStack password *(sensitive)*                 |
| `os_project_name`     | `demo`                        | OpenStack project / tenant name                  |
| `os_user_domain_id`   | `default`                     | Keystone v3 user domain ID                       |
| `os_project_domain_id`| `default`                     | Keystone v3 project domain ID                    |
| `os_region_name`      | `RegionOne`                   | OpenStack region                                 |
| `private_network_id`  | *(DevStack UUID)*             | UUID of the private network for both instances   |
| `floating_ip_pool`    | `public`                      | External network for floating IP allocation      |
| `image_id`            | `""`                          | Ubuntu 22.04 Glance UUID (empty = auto-download) |
| `flavor_name`         | `m1.small`                    | Instance flavor (≥ 1 GB RAM, ≥ 10 GB disk)       |
| `key_pair_name`       | `vpn-lab-key`                 | Name for the SSH key pair                        |
| `vpn_port`            | `51820`                       | UDP port for the VPN tunnel                      |

---

## File structure

```
exercises/exercise4-vpn-openstack/
├── main.tf                    # Provider, key pair, image, security groups, ports, instances
├── variables.tf               # All input variables with descriptions and defaults
├── outputs.tf                 # Test commands, SSH shortcuts, log commands
├── terraform.tfvars           # Active config (credentials + IDs) — not committed to Git
├── terraform.tfvars.example   # Template — copy to terraform.tfvars and edit
└── README.md                  # This file
```
