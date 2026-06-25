# OpenTofu — Basic OpenStack Instance with Web Server

Deploys a single Ubuntu 22.04 instance on OpenStack with:

- A **security group** allowing SSH (port 22), HTTP (port 80) and ICMP
- An **auto-generated SSH key pair** (private key saved locally as `basic-web-key.pem`)
- A **floating IP** so the instance is reachable from outside
- A **Python 3 HTTP server** (built-in, no internet needed) serving a test HTML page on port 80 via a systemd service

---

## Prerequisites — Fresh Computer Setup

Do these steps once on a machine that only has the `.tf` files (e.g. right after `git clone`).

### 1 — Install OpenTofu

```bash
# Ubuntu / Debian
curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb

# Verify
tofu version
```

> Full installation docs: https://opentofu.org/docs/intro/install/

### 2 — Make sure your OpenStack environment is reachable

This project targets a **DevStack** installation. Before running anything, confirm you can reach the Keystone API:

```bash
curl -s http://172.17.7.10/identity
```

You should get a JSON response. If not, check that DevStack is up and running.

**No need to source any OpenRC file!** Just edit `terraform.tfvars`:

```hcl
# OpenStack authentication
auth_url             = "http://your-openstack-ip/identity"
os_username          = "your-username"
os_password          = "your-password"
os_project_name      = "your-project"

# Network settings (find with: openstack network list)
private_network_id   = "your-private-network-id"
floating_ip_pool     = "public"

# Compute settings
image_id             = "your-ubuntu-22.04-image-id"
flavor_name          = "m1.small"
```

### 3 — Download the OpenTofu providers

Inside the project directory, run:

```bash
cd exercises/exercise2-openstack-instance
tofu init
```

This downloads the `openstack` and `local` providers into `.terraform/`. You only need to do this once (or again after changing provider versions).

---

## Configuration — What You Can Change

All settings are in **`variables.tf`**. The defaults work out of the box for a standard DevStack setup.

| Variable | Default | Description |
|---|---|---|
| `auth_url` | `http://172.17.7.10/identity` | Keystone authentication URL |
| `os_username` | `demo` | OpenStack username |
| `os_password` | `secret` | OpenStack password |
| `os_project_name` | `demo` | OpenStack project / tenant name |
| `private_network_id` | *(DevStack default UUID)* | UUID of the private network to attach the instance to |
| `floating_ip_pool` | `public` | External network to allocate the floating IP from |
| `image_id` | *(Ubuntu 22.04 UUID)* | Glance image ID — must exist in your OpenStack |
| `flavor_name` | `m1.ubuntu-vpn` | Instance flavor (CPU / RAM / disk) |

### Override without editing the file

Pass variables directly on the command line:

```bash
tofu apply -var="os_username=admin" -var="os_password=mysecret"
```

Or create a `terraform.tfvars` file (never commit this to Git if it contains passwords):

```hcl
# terraform.tfvars
os_username     = "admin"
os_password     = "mysecret"
os_project_name = "myproject"
```

---

## Deploy

```bash
# Preview what will be created
tofu plan

# Create all resources
tofu apply
```

Type `yes` when prompted (or add `-auto-approve` to skip the prompt).

**OpenTofu will create:**
1. Security group + rules (SSH, HTTP, ICMP)
2. SSH key pair (private key saved as `basic-web-key.pem`)
3. Network port
4. Floating IP (associated to the port)
5. Ubuntu 22.04 instance with the Python HTTP server

---

## After Deploy — Useful Commands

OpenTofu prints these as outputs after `apply`. You can also retrieve them anytime with `tofu output`.

### Test the web server

```bash
curl http://$(tofu output -raw floating_ip)
# or directly:
curl http://172.24.4.61
```

Expected response:

```html
<h1>Hello from OpenTofu + OpenStack!</h1>
<p>OpenStack provider and Tofu are working correctly.</p>
```

### SSH into the instance

```bash
ssh -i ./basic-web-key.pem ubuntu@$(tofu output -raw floating_ip)
# or directly:
ssh -i ./basic-web-key.pem ubuntu@172.24.4.61
```

> **Note:** If you run `tofu apply` again and the instance is recreated, the SSH host key changes.  
> Clear the old entry first: `ssh-keygen -R 172.24.4.61`

### Check the setup log

```bash
ssh -i ./basic-web-key.pem ubuntu@$(tofu output -raw floating_ip) \
  'sudo cat /var/log/userdata.log'
```

### Check the HTTP server service

```bash
ssh -i ./basic-web-key.pem ubuntu@$(tofu output -raw floating_ip) \
  'sudo systemctl status simple-http.service'
```

---

## Tear Down

```bash
tofu destroy
```

This removes all resources created by this project (instance, key pair, floating IP, port, security group).

---

## How the Web Server Works (No Internet Required)

Cloud-init runs the `user_data` script on first boot. The script:

1. Writes `/var/www/html/index.html` with a test HTML page
2. Creates a systemd service (`simple-http.service`) that runs:
   ```
   python3 -m http.server 80
   ```
3. Enables and starts the service immediately

Python 3 is pre-installed on the Ubuntu 22.04 cloud image, so **no `apt-get` or internet access is needed**.

---

## File Overview

```
exercises/exercise2-openstack-instance/
├── main.tf          # All resources (instance, network, security, key)
├── variables.tf     # Input variables with defaults
├── outputs.tf       # Floating IP, SSH command, curl test, log command
└── README.md        # This file
```
