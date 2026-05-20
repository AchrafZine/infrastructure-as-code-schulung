# WireGuard VPN — Two OpenStack Instances (DevStack)

## What This Does

Provisions **two Nova instances** connected by a **WireGuard VPN tunnel**:

| Instance | Role | Accessible from host? |
|----------|------|-----------------------|
| **Instance 1** (vpn-server) | Public web server + WireGuard gateway | ✅ Yes — via floating IP (SSH, HTTP, ping, WireGuard) |
| **Instance 2** (vpn-client) | Private web server, reachable only via VPN | ❌ No — no floating IP, security group blocks all public inbound |

**Communication flow:**
```
Your machine (host)
    │
    ├─ SSH / HTTP / ping ─────► Instance 1 (floating IP e.g. 172.24.x.x)
    │                                │
    │                         WireGuard tunnel (UDP 51820)
    │                                │
    └─ no direct access ──────────── ► Instance 2 (VPN tunnel IP 10.10.0.2 only)
```

---

## IPs Explained

| IP | Type | Used for |
|----|------|----------|
| Instance 1 floating IP (e.g. `172.24.4.x`) | Floating IP from `public` pool | Entry point: SSH + HTTP + ping from host |
| Instance 1 private IP (e.g. `10.0.0.x`) | OpenStack private network | Internal OpenStack routing only |
| `10.10.0.1` | WireGuard tunnel IP | Instance 1 address inside the VPN tunnel |
| Instance 2 private IP (e.g. `10.0.0.x`) | OpenStack private network — **no floating IP** | DevStack NAT used for outbound bootstrap only |
| `10.10.0.2` | WireGuard tunnel IP | **Only** address where Instance 2 is reachable |
| SSH key pair | Auto-generated RSA | Private key saved to `vpn-lab-key.pem` by OpenTofu |
| WireGuard keys | Generated at runtime with `wg genkey` | Exchanged between instances via SSH; never stored in state |

---

## What You Can Change (`variables.tf`)

| Variable | Default | Description |
|----------|---------|-------------|
| `auth_url` | `http://172.17.7.10/identity` | Keystone URL — update if `$HOST_IP` differs |
| `os_username` | `demo` | OpenStack username |
| `os_password` | `secret` | OpenStack password |
| `os_project_name` | `demo` | OpenStack project name |
| `private_network_id` | *(DevStack default UUID)* | ID of the `private` network — confirm with `openstack network list` |
| `floating_ip_pool` | `public` | External network for the server floating IP |
| `image_id` | *(Ubuntu 22.04 UUID)* | Glance image ID — leave empty to auto-download (~600MB) |
| `flavor_name` | `m1.ubuntu-vpn` | Flavor for both instances (≥1GB RAM, ≥10GB disk) |
| `key_pair_name` | `vpn-lab-key` | Name of key pair created in OpenStack; private key saved as `<name>.pem` |
| `vpn_port` | `51820` | UDP port WireGuard listens on |

> **No pre-existing `.pem` file needed.** OpenTofu creates the key pair automatically.

---

## Prerequisites — Fresh Computer Setup

### 1 — Install OpenTofu

```bash
# Ubuntu / Debian
curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb

tofu version   # Verify
```

### 2 — Source the OpenStack credentials

**Must be done before every `tofu` command.** The provider needs `OS_USER_DOMAIN_ID` and `OS_PROJECT_DOMAIN_ID` from the openrc file for Keystone v3 authentication.

```bash
source /opt/stack/data/devstack/openrc demo demo

# Verify
echo $OS_AUTH_URL       # http://172.17.7.10/identity
echo $OS_USER_DOMAIN_ID # default
```

### 3 — Check for conflicts from a previous deployment

```bash
openstack server list
openstack keypair list        | grep vpn-lab-key
openstack security group list | grep -E "vpn-server-sg|vpn-client-sg"

# If any exist from a previous run, destroy the old stack first:
tofu destroy -auto-approve
```

### 4 — Confirm the private network ID

```bash
openstack network list
# Confirm 14af0ead-ae4d-4265-a82c-d4240dda3959 is the 'private' network.
# If different, update private_network_id in variables.tf.
```

### 5 — Download the OpenTofu providers (first time only)

```bash
cd opentofu-openstack/vpn-setup
tofu init
```

---

## Deploy

```bash
cd opentofu-openstack/vpn-setup

# Source credentials first (see Prerequisites step 2)
source /opt/stack/data/devstack/openrc demo demo

tofu apply -auto-approve
```

OpenTofu creates in order:
1. SSH key pair → saves `vpn-lab-key.pem` locally
2. Security groups + rules
3. Server port + floating IP (stable, known before instances boot)
4. Client port (no floating IP)
5. **Instance 1** (vpn-server) — boots, installs WireGuard, starts web server, waits for client key
6. **Instance 2** (vpn-client) — boots, installs WireGuard, fetches server key, starts tunnel, runs self-test

```bash
# After apply finishes, wait for both cloud-init scripts to complete
# (WireGuard install + key exchange takes 3–6 minutes)
sleep 300
```

---

## How the Web Server Works (No Apache Needed)

Both instances use **Python 3's built-in HTTP server** as a systemd service — zero internet required for the web server itself:

```
/usr/bin/python3 -m http.server 80
WorkingDirectory: /var/www/html
```

Only `wireguard-tools` is installed via `apt-get` (the WireGuard kernel module is built into Ubuntu 22.04's kernel 5.15+). The user_data scripts also fix DNS before calling apt-get:

```bash
echo "nameserver 8.8.8.8" > /etc/resolv.conf
```

---

## Test Commands & Expected Output

### ✅ Test 1 — SSH to Instance 1 (should work)
```bash
ssh -i ./vpn-lab-key.pem ubuntu@$(tofu output -raw server_floating_ip)
```
**Expected:** Shell prompt on Instance 1.

---

### ✅ Test 2 — HTTP to Instance 1 (should work)
```bash
curl http://$(tofu output -raw server_floating_ip)
```
**Expected:**
```html
<h1>VPN SERVER — Instance 1 (OpenStack)</h1>
<p>This web server is publicly accessible from the internet.</p>
```

---

### ✅ Test 3 — Ping Instance 1 (should work)
```bash
ping -c 4 $(tofu output -raw server_floating_ip)
```
**Expected:** 4 packets, 0% packet loss.

---

### ✅ Test 4 — SSH from Instance 1 to Instance 2 via VPN (should work)
```bash
# First SSH into Instance 1, then from its shell:
ssh ubuntu@10.10.0.2
```
**Expected:** Shell on Instance 2 (hostname `vpn-client`).

---

### ✅ Test 5 — HTTP to Instance 2 from inside Instance 1 (should work)
```bash
# From inside Instance 1:
curl http://10.10.0.2
```
**Expected:**
```html
<h1>VPN CLIENT — Instance 2 (OpenStack)</h1>
<p>This web server is PRIVATE — reachable ONLY via the WireGuard VPN tunnel.</p>
```

---

### ✅ Test 6 — Ping Instance 2 from inside Instance 1 (should work)
```bash
# From inside Instance 1:
ping -c 4 10.10.0.2
```
**Expected:** 4 packets, 0% packet loss (through WireGuard tunnel).

---

### ❌ Test 7 — Direct SSH to Instance 2 from your machine (should FAIL)
```bash
# Instance 2 has no floating IP — get its private IP:
openstack server show vpn-client -f value -c addresses
# Output: private=10.0.0.x  (only private IP, no floating IP)

# Attempt direct connection — will timeout (SG blocks all public inbound):
ssh ubuntu@10.0.0.x
```
**Expected:** `Connection timed out`

---

### ❌ Test 8 — Direct HTTP to Instance 2 from your machine (should FAIL)
```bash
curl --connect-timeout 5 http://10.0.0.x   # Instance 2 private IP
```
**Expected:** `curl: (28) Connection timed out`

---

### ✅ Test 9 — WireGuard peer handshake verification
```bash
ssh -i ./vpn-lab-key.pem ubuntu@$(tofu output -raw server_floating_ip) 'sudo wg show'
```
**Expected:**
```
interface: wg0
  public key: <server-public-key>
  listening port: 51820

peer: <client-public-key>
  endpoint: 10.0.0.x:XXXXX
  allowed ips: 10.10.0.2/32
  latest handshake: X seconds ago
  transfer: X KiB received, X KiB sent
```
> `latest handshake` **must** appear. If missing, the tunnel is not established yet — wait and retry.

---

### ✅ Test 10 — Read VPN self-test results from Instance 2
```bash
# Via jump host (from your machine):
ssh -i ./vpn-lab-key.pem -J ubuntu@$(tofu output -raw server_floating_ip) ubuntu@10.10.0.2 \
  'cat /home/ubuntu/vpn_test.txt'
```
Or use the output shortcut:
```bash
eval "$(tofu output -raw jump_vpn_result)"
```

---

## Troubleshooting

| Problem | Likely cause | Fix |
|---------|--------------|-----|
| `apt-get` fails with DNS error | DevStack DHCP gave broken nameserver | DNS is overridden to 8.8.8.8 in user_data — check if NAT routing works: `openstack router show router1` |
| SSH times out to Instance 1 | Floating IP not ready | Wait 30s, check `openstack server show vpn-server` |
| `latest handshake` missing in `wg show` | cloud-init still running | Wait up to 6 min; check `sudo cat /var/log/userdata.log` on each instance |
| `wg-quick` fails: `RTNETLINK: File exists` | Old WireGuard interface left over | SSH in and run `sudo wg-quick down wg0` then `sudo wg-quick up wg0` |
| Security group duplicate error | Old stack resources still in OpenStack | Run `tofu destroy -auto-approve` then `tofu apply -auto-approve` |
| Key pair already exists | `vpn-lab-key` from old run still in OpenStack | `tofu destroy` first, or change `key_pair_name` in `variables.tf` |
| Client can't SSH to server during bootstrap | Server not ready yet | Client retries for up to 6 minutes — check server log first |

---

## Clean Up

```bash
tofu destroy -auto-approve

# Remove the local private key file (not deleted by destroy):
rm -f vpn-lab-key.pem
```
