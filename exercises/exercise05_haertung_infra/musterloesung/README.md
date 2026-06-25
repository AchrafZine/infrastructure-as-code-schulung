# Übung 5: Infrastruktur härten — SSH, Firewall & Fail2Ban

Deploys a **hardened EC2 instance** on AWS with three security layers stacked on top of each other:

| Layer | Technology | Level |
|-------|-----------|-------|
| 1 | AWS Security Group | Cloud firewall — filters before packets reach the VM |
| 2 | firewalld | OS firewall — second barrier at the operating system level |
| 3 | Fail2Ban | Brute-force protection — auto-bans IPs after too many failed SSH logins |

**What gets hardened automatically on first boot:**
- Root login disabled (`PermitRootLogin no`)
- Password authentication disabled (SSH key only)
- SSH moved from port 22 → **port 2222**
- firewalld default zone set to `drop` (deny all incoming, allow only 2222 + 443)
- Fail2Ban configured to ban IPs after 5 failed attempts for 1 hour
- Automatic security updates enabled via `dnf-automatic`

> **Hinweis zu firewalld vs. UFW:** UFW ist auf Amazon Linux 2023 **nicht** in den
> Paketquellen verfügbar. Diese Lösung verwendet `firewalld`, das auf AL2023 vorinstalliert
> ist und denselben Zweck erfüllt.

---

## Prerequisites

- Übung 1 (AWS Hello World) abgeschlossen
- OpenTofu installiert: `tofu --version`
- AWS credentials in `~/.aws/credentials` (aus dem AWS Academy Learner Lab kopieren)

```bash
aws sts get-caller-identity
```

A successful response shows your AWS Account ID, User ID, and ARN.

---

## Schritt 1: OpenTofu initialisieren

```bash
cd exercises/exercise5_haertung_infra/code
tofu init
```

**Expected output:**
```
Initializing the backend...
Initializing provider plugins...
- Finding hashicorp/aws versions matching "~> 5.0"...
- Finding hashicorp/tls versions matching "~> 4.0"...
- Finding hashicorp/local versions matching "~> 2.0"...
- Installing hashicorp/aws v5.x.x...
- Installing hashicorp/tls v4.x.x...
- Installing hashicorp/local v2.x.x...

OpenTofu has been successfully initialized!
```

---

## Schritt 2: Plan prüfen (optional)

```bash
tofu plan
```

**Expected:** OpenTofu shows 4 resources to create:
- `tls_private_key.deployer_key`
- `local_file.private_key`
- `aws_key_pair.deployer_key`
- `aws_security_group.hardened_sg`
- `aws_instance.hardened_instance`

---

## Schritt 3: Deployen

```bash
tofu apply
```

Type `yes` when prompted. OpenTofu will:

1. Generate an RSA-4096 SSH key pair in memory
2. Register the public key in AWS EC2
3. Save the private key locally as `iac-schulung-key.pem` (permissions: `0400`)
4. Query AWS for the latest Amazon Linux 2023 AMI
5. Create the hardened security group (ports 2222 + 443 only)
6. Launch the EC2 instance with the `user_data` hardening script

**Expected output:**
```
aws_key_pair.deployer_key: Creating...
aws_security_group.hardened_sg: Creating...
aws_key_pair.deployer_key: Creation complete after 1s
aws_security_group.hardened_sg: Creation complete after 3s
aws_instance.hardened_instance: Creating...
aws_instance.hardened_instance: Creation complete after 32s

Apply complete! Resources: 5 added, 0 changed, 0 destroyed.

Outputs:

instance_ip      = "54.123.45.67"
private_key_path = "./iac-schulung-key.pem"
ssh_command      = "ssh -p 2222 -i ./iac-schulung-key.pem ec2-user@54.123.45.67"
```

> Der SSH-Key (`iac-schulung-key.pem`) wird automatisch im Projektverzeichnis gespeichert.
> Kein manuelles `ssh-keygen` oder `chmod 400` nötig.

---

## Schritt 4: Warten bis Cloud-Init fertig ist

The `user_data` script runs after the instance boots. Wait **~2 minutes** before connecting:

```bash
echo "Waiting 2 minutes for cloud-init to finish..."
sleep 120
```

You can monitor progress by checking the cloud-init log once you're connected (see verification below).

---

## Schritt 5: Verbindung testen

### ✅ Test 1 — SSH über Port 2222 (soll funktionieren)

```bash
ssh -p 2222 -i ./iac-schulung-key.pem ec2-user@$(tofu output -raw instance_ip)
# or copy the ready-made command directly:
$(tofu output -raw ssh_command)
```

**Expected:**
```
   ,     #_
   ~\_  ####_        Amazon Linux 2023
  ~~  \_#####\
  ~~     \###|
  ~~       \#/ ___   https://aws.amazon.com/linux/amazon-linux-2023
   ~~       V~' '->
    ~~~         /
      ~~._.   _/
         _/ _/
       _/m/'

[ec2-user@ip-172-31-xx-xx ~]$
```

---

### ❌ Test 2 — SSH über Port 22 (soll NICHT funktionieren)

```bash
ssh ec2-user@$(tofu output -raw instance_ip)
```

**Expected:** `ssh: connect to host xx.xx.xx.xx port 22: Connection timed out`

This is the desired behaviour — the AWS Security Group silently drops packets on port 22 before they even reach the VM. `Connection timed out` (not `Connection refused`) is correct here: "refused" means the port was reachable but nothing listened; "timed out" means the packet was dropped entirely.

---

### ✅ Test 3 — firewalld-Status prüfen (von innerhalb der VM)

```bash
# From inside the VM (after Test 1 SSH connection):
sudo firewall-cmd --list-all
```

**Expected output:**
```
drop (active)
  target: DROP
  icmp-block-inversion: no
  interfaces: eth0
  sources:
  services:
  ports: 2222/tcp 443/tcp
  protocols:
  forward: yes
  masquerade: no
  forward-ports:
  source-ports:
  icmp-blocks:
  rich rules:
```

Key things to verify: `target: DROP` and `ports: 2222/tcp 443/tcp`

---

### ✅ Test 4 — Fail2Ban-Status prüfen

```bash
sudo fail2ban-client status sshd
```

**Expected output:**
```
Status for the jail: sshd
|- Filter
|  |- Currently failed: 0
|  |- Total failed:     0
|  `- Journal matches:  _SYSTEMD_UNIT=sshd.service + _COMM=sshd
`- Actions
   |- Currently banned: 0
   |- Total banned:     0
   `- Banned IP list:
```

---

### ✅ Test 5 — Härtungs-Log prüfen

```bash
cat /var/log/hardening.log
```

**Expected:** `Haertung abgeschlossen!`

If this line is missing, cloud-init did not finish successfully. Check:

```bash
sudo cat /var/log/cloud-init-output.log | tail -50
```

---

### ✅ Test 6 — SSH-Konfiguration prüfen

```bash
sudo grep -E "^(Port|PermitRootLogin|PasswordAuthentication)" /etc/ssh/sshd_config
```

**Expected:**
```
Port 2222
PermitRootLogin no
PasswordAuthentication no
```

---

## Schritt 6: Aufräumen

```bash
tofu destroy
```

**Expected output:**
```
aws_instance.hardened_instance: Destroying...
aws_instance.hardened_instance: Destruction complete after 32s
aws_security_group.hardened_sg: Destroying...
aws_security_group.hardened_sg: Destruction complete after 3s
aws_key_pair.deployer_key: Destroying...
aws_key_pair.deployer_key: Destruction complete after 1s

Destroy complete! Resources: 5 destroyed.
```

```bash
# Remove the local key file
rm -f ./iac-schulung-key.pem
```

---

## Architecture overview

```
Internet
    │
    │  port 2222 (SSH) ─────► AWS Security Group ─────► firewalld (OS) ─────► sshd
    │  port 443  (HTTPS) ───► AWS Security Group ─────► firewalld (OS) ─────► (app)
    │  port 22   (SSH)  ───► BLOCKED by Security Group ✗
    │  all other ports  ───► BLOCKED by Security Group ✗
    │
    └─► Brute force attempts on port 2222
             └─► Fail2Ban watches /var/log/secure
                      └─► 5 failed attempts in 10 min → IP banned for 1 hour
```

---

## How the hardening works

### Why `user_data` and not manual setup?

`user_data` is a Bash script passed to AWS at instance creation time. AWS feeds it to `cloud-init`, which runs it automatically as root on first boot. This means the entire hardening happens without any manual SSH connection — the instance is secured before you even connect for the first time.

### Why `set -e`?

`set -e` at the top of the script means: if any command fails, stop immediately. This prevents partial hardening (e.g. SSH port changed but Fail2Ban not installed) from going unnoticed.

### Why firewalld and not UFW?

UFW is designed for Debian/Ubuntu systems and is not available in Amazon Linux 2023 package repositories. `firewalld` is the standard firewall on Red Hat-based systems (RHEL, Fedora, Amazon Linux) and comes pre-installed on AL2023. The concepts are identical:

| UFW | firewalld equivalent |
|-----|---------------------|
| `ufw default deny incoming` | `firewall-cmd --set-default-zone=drop` |
| `ufw allow 2222/tcp` | `firewall-cmd --permanent --add-port=2222/tcp` |
| `ufw --force enable` | `firewall-cmd --reload` |

### Why port 2222 instead of 22?

Port 22 is the default SSH port. Automated bots constantly scan the internet on port 22 looking for weak credentials. Moving SSH to port 2222 is "security by obscurity" — it reduces log noise significantly. It is **not** a substitute for proper authentication, but it is a useful first layer.

---

## Häufige Fehler und Lösungen

| Fehler | Ursache | Lösung |
|--------|---------|--------|
| `Connection refused` auf Port 2222 | Cloud-Init noch nicht fertig | 2 Minuten warten, dann erneut versuchen |
| `Permission denied (publickey)` | Key-Datei hat falsche Berechtigungen | `chmod 400 iac-schulung-key.pem` |
| `InvalidKeyPair.Duplicate` | Key-Name bereits in AWS vorhanden | `tofu destroy` zuerst, oder `key_name` in `main.tf` ändern |
| Fail2Ban nicht aktiv | `dnf install fail2ban` fehlgeschlagen | `sudo cat /var/log/cloud-init-output.log` prüfen |
| `firewall-cmd: command not found` | firewalld nicht gestartet | `sudo systemctl start firewalld` |
| SSH hängt beim Verbinden | Security Group falsch konfiguriert | `tofu output` prüfen, Port 2222 in Security Group bestätigen |

---

## File overview

```
exercise5_haertung_infra/
├── aufgabe/
│   └── aufgabe5_haertung_infra.tex    # Aufgabenblatt für Teilnehmer
├── code/
│   └── main.tf                        # Vollständige Lösung (alle Ressourcen in einer Datei)
└── musterloesung/
    ├── README.md                      # Diese Datei
    └── musterloesung5_haertung_infra.tex  # Erklärungen und Musterlösung (LaTeX)
```

## What `main.tf` contains

| Resource | Type | Purpose |
|----------|------|---------|
| `tls_private_key.deployer_key` | `tls_private_key` | Generates RSA-4096 key pair in memory |
| `aws_key_pair.deployer_key` | `aws_key_pair` | Registers public key in AWS EC2 |
| `local_file.private_key` | `local_file` | Saves private key as `iac-schulung-key.pem` (0400) |
| `data.aws_ami.amazon_linux` | `data` | Queries AWS for latest Amazon Linux 2023 AMI |
| `aws_security_group.hardened_sg` | `aws_security_group` | Cloud firewall: only ports 2222 + 443 inbound |
| `aws_instance.hardened_instance` | `aws_instance` | EC2 instance with `user_data` hardening script |
