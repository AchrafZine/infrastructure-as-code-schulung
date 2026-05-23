# WireGuard VPN + EC2 Setup

## What This Does

Provisions **two EC2 instances** connected by a WireGuard VPN tunnel:

| Instance | Role | Accessible from internet? |
|----------|------|--------------------------|
| **Instance 1** (VPN Server) | Public web server + WireGuard endpoint | ✅ Yes (SSH, HTTP, ping, WireGuard) |
| **Instance 2** (VPN Client) | Private web server, reachable only via VPN | ❌ No (SG blocks all public inbound) |

**Communication flow:**
```
Your machine
    │
    ├─ SSH / HTTP / ping ─────► Instance 1 (public Elastic IP e.g. 52.x.x.x)
    │                                │
    │                         WireGuard tunnel (UDP 51820)
    │                                │
    └─ no direct access ──────────── ► Instance 2 (VPN IP 10.10.0.2 only)
```

---

## IPs Explained

| IP | Type | Origin | Used for |
|----|------|--------|----------|
| Instance 1 public IP (e.g. `52.4.62.90`) | **Static Elastic IP** | Allocated by Terraform before instance creation | Your entry point: SSH + HTTP + ping from internet |
| Instance 1 private AWS IP (e.g. `172.31.x.x`) | AWS VPC private IP | Auto-assigned by AWS | Internal AWS routing only |
| `10.10.0.1` | **WireGuard tunnel IP** | Hardcoded in `wg0.conf` by user_data | Instance 1's address inside the VPN tunnel |
| Instance 2 public IP | Temporary, auto-assigned | AWS default-VPC | Used only during bootstrap (apt-get + SSH key exchange). **SG blocks all inbound** so it is useless after that. |
| `10.10.0.2` | **WireGuard tunnel IP** | Hardcoded in `wg0.conf` by user_data | The only address where Instance 2 is reachable |
| WireGuard private keys | Generated at runtime | `wg genkey` inside user_data | Never leave the instances, not stored in Terraform state |
| WireGuard public keys | Generated at runtime | `wg pubkey` inside user_data | Exchanged via SSH during bootstrap |

---

## What You Can Change (`variables.tf`)

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `us-east-1` | AWS region to deploy in |
| `instance_type` | `t2.micro` | EC2 instance type (free-tier eligible) |
| `ami_id` | `""` (auto) | Leave empty to auto-select latest Ubuntu 22.04, or set a specific AMI ID |
| `key_name` | `my-key-pair` | Name of your existing SSH key pair in AWS |
| `private_key_path` | `my-key-pair.pem` | Path to your local `.pem` key file (embedded into instances for WireGuard key exchange) |
| `vpn_port` | `51820` | UDP port WireGuard listens on |

---

## Before Running `tofu apply`

**1. Check for and remove conflicting AWS resources** from a previous deployment:
```bash
aws ec2 describe-security-groups \
  --filters "Name=group-name,Values=vpn-server-sg,vpn-client-sg" \
  --query "SecurityGroups[*].{Name:GroupName,ID:GroupId}" \
  --output table

# If resources exist, destroy the old stack first
tofu destroy -auto-approve
```

**2. Ensure your key pair exists in AWS:**
```bash
aws ec2 describe-key-pairs --key-names my-key-pair --region us-east-1
```
If it doesn't exist, create it:
```bash
aws ec2 create-key-pair \
  --key-name my-key-pair \
  --key-type rsa \
  --query "KeyMaterial" \
  --output text > my-key-pair.pem
chmod 400 my-key-pair.pem
```

**3. Ensure your `.pem` file is in the project directory:**
```bash
ls -la my-key-pair.pem   # Must exist here
```

**4. Confirm AWS credentials work:**
```bash
aws sts get-caller-identity
```

---

## Deploy from Scratch

```bash
cd opentofu/basic-ec2

tofu init          # Download AWS provider (first time only)
tofu apply -auto-approve

# Wait 5 minutes for both instances to finish bootstrapping
sleep 300
```

---

## Test Commands & Expected Output

### ✅ Test 1 — SSH from your machine to Instance 1 (should work)
```bash
ssh -i my-key-pair.pem ubuntu@$(tofu output -raw server_ip)
```
**Expected:** You get a shell prompt on Instance 1.

---

### ✅ Test 2 — HTTP from your machine to Instance 1 (should work)
```bash
curl http://$(tofu output -raw server_ip)
```
**Expected:**
```html
<h1>VPN SERVER — Instance 1</h1>
<p>This web server is publicly accessible from the internet.</p>
```

---

### ✅ Test 3 — Ping Instance 1 from your machine (should work)
```bash
ping -c 4 $(tofu output -raw server_ip)
```
**Expected:**
```
64 bytes from 52.4.62.90: icmp_seq=1 ttl=44 time=X ms
...
4 packets transmitted, 4 received, 0% packet loss
```

---

### ✅ Test 4 — SSH from Instance 1 to Instance 2 via VPN (should work)
```bash
# First SSH into Instance 1, then run:
ssh ubuntu@10.10.0.2
```
**Expected:** Shell on Instance 2 (hostname `ip-172-31-x-x`).

---

### ✅ Test 5 — HTTP to Instance 2 from inside Instance 1 (should work)
```bash
# Run from inside Instance 1:
curl http://10.10.0.2
```
**Expected:**
```html
<h1>VPN CLIENT — Instance 2</h1>
<p>This web server is PRIVATE — reachable ONLY via the VPN tunnel.</p>
```

---

### ✅ Test 6 — Ping Instance 2 from inside Instance 1 (should work)
```bash
# Run from inside Instance 1:
ping -c 4 10.10.0.2
```
**Expected:** 4 packets, 0% loss (through WireGuard tunnel).

---

### ❌ Test 7 — Direct SSH to Instance 2 from your machine (should FAIL)
```bash
# Get Instance 2's ephemeral public IP:
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=vpn-client" \
  --query "Reservations[*].Instances[*].PublicIpAddress" \
  --output text

ssh -i my-key-pair.pem ubuntu@<INSTANCE2_PUBLIC_IP>
```
**Expected:** `ssh: connect to host ... port 22: Connection timed out`

---

### ❌ Test 8 — Direct HTTP to Instance 2 from your machine (should FAIL)
```bash
curl --connect-timeout 5 http://<INSTANCE2_PUBLIC_IP>
```
**Expected:** `curl: (28) Connection timed out`

---

### ❌ Test 9 — Ping Instance 2 directly from your machine (should FAIL)
```bash
# 10.10.0.2 is only routable through the VPN tunnel
ping -c 4 10.10.0.2
```
**Expected:** `100% packet loss` (no route to VPN subnet from the internet)

---

### ✅ Test 10 — Verify WireGuard peer handshake (from your machine)
```bash
ssh -i my-key-pair.pem ubuntu@$(tofu output -raw server_ip) 'sudo wg show'
```
**Expected:**
```
interface: wg0
  public key: <server-public-key>
  listening port: 51820

peer: <client-public-key>
  endpoint: <instance2-temp-ip>:XXXXX
  allowed ips: 10.10.0.2/32
  latest handshake: X seconds ago
  transfer: X KiB received, X KiB sent
```
> `latest handshake` must be present — if missing the tunnel is not up yet (wait more and retry).

---

## Clean Up

```bash
tofu destroy -auto-approve
```
