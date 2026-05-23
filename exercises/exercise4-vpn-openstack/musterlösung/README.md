# Exercise 4 — VPN Setup on OpenStack (WireGuard)

## User Story

Als Entwickler möchte ich eine zweite EC2-Instanz deployen, damit wir eine Basis für Netzwerkkommunikation durch VPN haben.

## Akzeptanzkriterien

- ✅ Zwei Instanzen werden erstellt
- ✅ Beide kommunizieren durch VPN-Tunnel nur miteinander
- ✅ Ressourcen sind im Code definiert
- ✅ `tofu destroy` funktioniert

---

## What This Does

Provisions **two Nova instances** connected by a **WireGuard VPN tunnel**:

| Instance | Role | Accessible from host? |
|----------|------|-----------------------|
| **Instance 1** (vpn-server) | Public web server + WireGuard gateway | ✅ Yes — via floating IP (SSH, HTTP, ping) |
| **Instance 2** (vpn-client) | Private web server, reachable only via VPN | ❌ No — no floating IP, security group blocks all public inbound |

**Communication flow:**
```
Your machine (host)
    │
    ├─ SSH / HTTP / ping ─────► Instance 1 (floating IP e.g. 172.24.x.x)
    │                                │
    │                         WireGuard tunnel (UDP 51820)
    │                                │
    └─ no direct access ─────────────► Instance 2 (VPN tunnel IP 10.10.0.2 only)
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

---

## What You Can Change (`variables.tf`)

| Variable | Default | Description |
|----------|---------|-------------|
| `auth_url` | `http://172.17.7.10/identity` | Keystone URL |
| `os_username` | `demo` | OpenStack username |
| `os_password` | `secret` | OpenStack password |
| `os_project_name` | `demo` | OpenStack project name |
| `private_network_id` | *(DevStack default UUID)* | ID of the `private` network |
| `floating_ip_pool` | `public` | External network for the server floating IP |
| `image_id` | *(Ubuntu 22.04 UUID)* | Glance image ID |
| `flavor_name` | `m1.ubuntu-vpn` | Flavor for both instances |
| `key_pair_name` | `vpn-lab-key` | Name of key pair created in OpenStack |
| `vpn_port` | `51820` | UDP port WireGuard listens on |

---

## Prerequisites

### 1 — Install OpenTofu

```bash
curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb
tofu version
```

### 2 — Source OpenStack credentials

```bash
source /opt/stack/data/devstack/openrc demo demo
echo $OS_AUTH_URL
```

### 3 — Check for conflicts from a previous deployment

```bash
openstack server list
openstack keypair list        | grep vpn-lab-key
openstack security group list | grep -E "vpn-server-sg|vpn-client-sg"

# If any exist, destroy the old stack first:
tofu destroy -auto-approve
```

### 4 — Confirm the private network ID

```bash
openstack network list
# Confirm the UUID matches private_network_id in variables.tf
```

### 5 — Initialize OpenTofu providers (first time only)

```bash
cd exercises/exercise4-vpn-openstack
tofu init
```

---

## Deploy

```bash
cd exercises/exercise4-vpn-openstack

source /opt/stack/data/devstack/openrc demo demo

tofu apply -auto-approve
```

OpenTofu creates in order:
1. SSH key pair → saves `vpn-lab-key.pem` locally
2. Security groups + rules
3. Server port + floating IP
4. Client port (no floating IP)
5. **Instance 1** (vpn-server) — boots, installs WireGuard, waits for client key
6. **Instance 2** (vpn-client) — boots, installs WireGuard, exchanges keys, starts tunnel

```bash
# Wait for both cloud-init scripts to complete (3–6 minutes)
sleep 300
```

---

## Test Commands & Expected Output

### ✅ Test 1 — SSH to Instance 1 (should work)
```bash
ssh -i ./vpn-lab-key.pem ubuntu@$(tofu output -raw server_floating_ip)
```
**Expected:** Shell prompt on Instance 1.

### ✅ Test 2 — HTTP to Instance 1 (should work)
```bash
curl http://$(tofu output -raw server_floating_ip)
```
**Expected:**
```
VPN SERVER — Instance 1 (OpenStack)
```

### ✅ Test 3 — Ping Instance 1 (should work)
```bash
ping -c 4 $(tofu output -raw server_floating_ip)
```
**Expected:** 4 packets, 0% packet loss.

### ✅ Test 4 — SSH from Instance 1 to Instance 2 via VPN (should work)
```bash
# From inside Instance 1:
ssh ubuntu@10.10.0.2
```
**Expected:** Shell on Instance 2.

### ✅ Test 5 — HTTP to Instance 2 via VPN (should work)
```bash
# From inside Instance 1:
curl http://10.10.0.2
```
**Expected:**
```
VPN CLIENT — Instance 2 (OpenStack)
```

### ✅ Test 6 — WireGuard peer handshake verification
```bash
ssh -i ./vpn-lab-key.pem ubuntu@$(tofu output -raw server_floating_ip) 'sudo wg show'
```
**Expected:** `latest handshake` must appear — confirms tunnel is established.

### ❌ Test 7 — Direct SSH to Instance 2 from your machine (should FAIL)
```bash
ssh ubuntu@<Instance2-private-IP>
```
**Expected:** `Connection timed out` — no floating IP, security group blocks all public inbound.

### ❌ Test 8 — Direct HTTP to Instance 2 from your machine (should FAIL)
```bash
curl --connect-timeout 5 http://<Instance2-private-IP>
```
**Expected:** `curl: (28) Connection timed out`

---

## Troubleshooting

| Problem | Likely cause | Fix |
|---------|--------------|-----|
| `apt-get` fails with DNS error | Broken nameserver | DNS is overridden to 8.8.8.8 in user_data |
| SSH times out to Instance 1 | Floating IP not ready | Wait 30s, check `openstack server show vpn-server` |
| `latest handshake` missing in `wg show` | cloud-init still running | Wait up to 6 min; check `sudo cat /var/log/userdata.log` |
| Security group duplicate error | Old stack resources still in OpenStack | Run `tofu destroy -auto-approve` first |
| Key pair already exists | `vpn-lab-key` from old run | `tofu destroy` first, or change `key_pair_name` in `variables.tf` |

---

## Clean Up

```bash
tofu destroy -auto-approve

# Remove the local private key file:
rm -f vpn-lab-key.pem
```
