# OpenTofu Installation unter Ubuntu/Debian-basierten Linux-Systemen

## Offizielle Installationsanleitung

Diese Anleitung beschreibt die Installation von OpenTofu auf Debian-basierten Linux-Distributionen (einschließlich Ubuntu) über das offizielle Debian-Repository.

---

## Voraussetzungen

- Ein Debian-basiertes Linux-System (Ubuntu, Debian, etc.)
- Sudo-Rechte
- Internetverbindung

---

## Installation mit dem Installationsskript (empfohlen)

### Schritt 1: Installationsskript herunterladen

```bash
curl --proto '=https' --tlsv1.2 -fsSL https://get.opentofu.org/install-opentofu.sh -o install-opentofu.sh
```

Alternativ mit `wget`:

```bash
wget --secure-protocol=TLSv1_2 --https-only https://get.opentofu.org/install-opentofu.sh -O install-opentofu.sh
```

### Schritt 2: Ausführungsberechtigung erteilen

```bash
chmod +x install-opentofu.sh
```

### Schritt 3: Installer ausführen

```bash
./install-opentofu.sh --install-method deb
```

### Schritt 4: Installer entfernen (optional)

```bash
rm -f install-opentofu.sh
```

---

## Manuelle Schritt-für-Schritt-Installation

### Schritt 1: Benötigte Werkzeuge installieren

```bash
sudo apt-get update
sudo apt-get install -y apt-transport-https ca-certificates curl gnupg
```

### Schritt 2: OpenTofu GPG-Schlüssel einrichten

```bash
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://get.opentofu.org/opentofu.gpg | sudo tee /etc/apt/keyrings/opentofu.gpg >/dev/null
curl -fsSL https://packages.opentofu.org/opentofu/tofu/gpgkey | sudo gpg --no-tty --batch --dearmor -o /etc/apt/keyrings/opentofu-repo.gpg >/dev/null
sudo chmod a+r /etc/apt/keyrings/opentofu.gpg /etc/apt/keyrings/opentofu-repo.gpg
```

### Schritt 3: OpenTofu-Quellliste erstellen

```bash
echo \
  "deb [signed-by=/etc/apt/keyrings/opentofu.gpg,/etc/apt/keyrings/opentofu-repo.gpg] https://packages.opentofu.org/opentofu/tofu/any/ any main
deb-src [signed-by=/etc/apt/keyrings/opentofu.gpg,/etc/apt/keyrings/opentofu-repo.gpg] https://packages.opentofu.org/opentofu/tofu/any/ any main" | \
  sudo tee /etc/apt/sources.list.d/opentofu.list > /dev/null
sudo chmod a+r /etc/apt/sources.list.d/opentofu.list
```

### Schritt 4: OpenTofu installieren

```bash
sudo apt-get update
sudo apt-get install -y tofu
```

---

## Installation überprüfen

Nach der Installation können Sie die erfolgreiche Installation mit folgendem Befehl überprüfen:

```bash
tofu --version
```

---

## Übungsdatei: main.tf

> **WICHTIG:** Die Test-Konfigurationsdatei für die Übung befindet sich im gleichen Verzeichnis wie diese README.md Datei unter dem Namen `main.tf`.

### Speicherort

```
ihr-uebungsordner/
├── README.md      (diese Datei)
├── main.tf        (die OpenTofu Konfigurationsdatei - HIER befindet sich der Code)
└── hello.txt      (wird automatisch von OpenTofu erstellt nach `tofu apply`)
```

### Was die Datei main.tf bewirkt

| Bestandteil | Beschreibung |
|-------------|--------------|
| **Provider** | Verwendet den `local` Provider von HashiCorp |
| **Resource** | `local_file` mit dem internen Namen `"hello"` |
| **Content** | Schreibt den Text `"Hello IaC"` in die Datei |
| **Filename** | Erstellt eine Datei namens `hello.txt` im aktuellen Verzeichnis |

**Code-Erklärung:**

```hcl
terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"    # Provider für lokale Dateioperationen
      version = "~> 2.4"             # Version 2.4.x
    }
  }
}

resource "local_file" "hello" {
  content  = "Hello IaC"             # Der Inhalt der Datei
  filename = "${path.module}/hello.txt"  # Tatsächlicher Dateiname auf der Festplatte
}
```

**Hinweis zum Namen:** 
- `"hello"` (nach `local_file`) ist ein **interner Bezeichner** für OpenTofu - nicht der Dateiname!
- `"hello.txt"` ist der **tatsächliche Dateiname** auf Ihrem Computer

### Erwartete Ausgabe

| Schritt | Befehl | Erwartete Ausgabe |
|---------|--------|-------------------|
| 1 | `tofu init` | Initialisiert das Verzeichnis, lädt den local-Provider herunter |
| 2 | `tofu plan` | Zeigt an, dass eine Datei erstellt wird |
| 3 | `tofu apply` | Fordert zur Bestätigung auf (yes/no) - geben Sie `yes` ein |
| 4 | `tofu apply` (nach Bestätigung) | OpenTofu erstellt die Datei und zeigt Erfolgsmeldung an |

**Nach erfolgreicher Ausführung:**
```bash
$ ls -la hello.txt
-rw-rw-r-- 1 benutzer benutzer 9 Apr 23 10:00 hello.txt

$ cat hello.txt
Hello IaC
```

### Fehlerbehebung

| Problem | Lösung |
|---------|--------|
| `command not found: tofu` | OpenTofu wurde nicht richtig installiert - führen Sie die Installation erneut durch |
| `no provider found` | Vergessen, `tofu init` auszuführen |
| `permission denied` | Keine Schreibrechte im aktuellen Verzeichnis - wechseln Sie in ein Verzeichnis mit Schreibrechten |

---

# OpenStack Installation via DevStack

Diese Anleitung beschreibt die Installation von OpenStack auf einem Ubuntu-System mit DevStack.

> **⚠ Ubuntu-Versionsanforderung:** DevStack unterstützt nur **Ubuntu 22.04 (Jammy)** oder **Ubuntu 24.04 (Noble)**.

---

## Schritt 1: Benutzer `stack` anlegen

```bash
sudo useradd -s /bin/bash -d /opt/stack -m stack
sudo chmod +x /opt/stack
echo "stack ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/stack
```

## Schritt 2: Zum `stack`-Benutzer wechseln und DevStack klonen

```bash
sudo -u stack -i
git clone https://opendev.org/openstack/devstack
cd devstack
```

## Schritt 3: `local.conf` erstellen

Ermitteln Sie zunächst die primäre IP-Adresse und Netzwerkschnittstelle Ihres Rechners:

```bash
ip route | grep default
```

Beispiel-Ausgabe und Bedeutung der Felder:

```
default via 10.0.2.2 dev enp0s3 proto dhcp src 10.0.2.15 metric 100
                 │           │              │
                 │           └── INTERFACE   └── YOUR_IP (diese IP für HOST_IP verwenden)
                 └── Gateway (ignorieren)
```

Extrahieren Sie die beiden Werte automatisch und schreiben Sie `local.conf`:

```bash
HOST_IP=$(ip route get 1.1.1.1 | grep -oP 'src \K[\d.]+')

echo "HOST_IP=$HOST_IP"        # z.B. 10.0.2.15 oder 172.17.7.10

cat > local.conf << EOF
[[local|localrc]]
HOST_IP=${HOST_IP}
ADMIN_PASSWORD=secret
DATABASE_PASSWORD=secret
RABBIT_PASSWORD=secret
SERVICE_PASSWORD=secret
EOF

# Überprüfen, ob die Datei korrekt ist:
cat local.conf
```

> **VirtualBox / NAT:** Ihre IP wird wahrscheinlich `10.0.2.15` und das Interface `enp0s3` sein. Das ist normal.
> **Dedizierter Server / Uni-Labor-Rechner:** Ihre IP könnte `172.17.x.x` oder ähnlich sein.

---

## Schritt 4: PRE-FLIGHT CHECK — Internet / DNS überprüfen

DevStack lädt viele Pakete und Git-Repositories herunter. Ohne funktionierendes DNS schlägt `./stack.sh` fehl.

```bash
# DNS-Auflösung testen — muss erfolgreich sein
ping -c 1 github.com
# Oder:
nslookup github.com

# Git-Cloning testen — muss erfolgreich sein
git ls-remote https://opendev.org/openstack/devstack HEAD
```

> **Falls DNS fehlschlägt ("Temporary failure in name resolution"):**
>
> **VirtualBox / NAT-Netzwerk:** Die `/etc/resolv.conf` der VM zeigt möglicherweise auf einen nicht funktionierenden DNS.
> 1. Aktuellen DNS prüfen: `cat /etc/resolv.conf`
> 2. Temporär einen funktionierenden DNS setzen: `sudo bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf'`
> 3. Erneut testen: `ping -c 1 github.com`
> 4. Falls es funktioniert, DNS permanent machen durch Bearbeiten von `/etc/systemd/resolved.conf` oder der Netplan-Konfiguration.
>
> **Universität / eingeschränktes Netzwerk:** Einige Netzwerke blockieren GitHub oder limitieren DNS. Versuchen Sie:
> 1. `ping 8.8.8.8` — wenn das funktioniert, aber `ping github.com` fehlschlägt, liegt es rein an DNS.
> 2. Wenn `ping 8.8.8.8` ebenfalls fehlschlägt, gibt es keine Internet-Route — überprüfen Sie Ihre Netzwerkkonfiguration.
> 3. Falls Sie hinter einem Proxy sind, exportieren Sie `http_proxy`/`https_proxy` vor dem Ausführen von `./stack.sh`.

---

## Schritt 4.5: Fix für Python 3.12 / Ubuntu 24.04 — Fehlende pip-Module

Auf **Ubuntu 24.04 (Noble)** mit **Python 3.12** bricht DevStack's `./stack.sh` mehrfach mit `ModuleNotFoundError` ab, weil Module importiert werden **bevor** sie installiert sind (Race-Condition in der Ausführungsreihenfolge).

**Bekannte Fehler:**
- `ModuleNotFoundError: No module named 'neutron'`
- `ModuleNotFoundError: No module named 'pyroute2'`

### Fix — Alle fehlenden Module auf einmal installieren (vor `./stack.sh`):

```bash
# Als stack-Benutzer im DevStack-Verzeichnis:
pip install neutron pyroute2 --break-system-packages
```

> **Warum `--break-system-packages`?** Ubuntu 24.04 markiert die systemweite Python-Installation als "externally managed" (PEP 668). Ohne `--break-system-packages` erhalten Sie:
> ```
> error: externally-managed-environment
> ```
> Das ist für DevStack unproblematisch, da DevStack sein eigenes Virtual Environment verwendet.

Falls `pip` nicht verfügbar ist:

```bash
sudo apt install -y python3-pip
pip install neutron pyroute2 --break-system-packages
```

**Hintergrund:** Diese Module werden später von DevStack ohnehin installiert. Die Vorab-Installation stellt nur sicher, dass sie beim Konfigurationsschritt bereits existieren. Keine Seiteneffekte — die DevStack-Installation überschreibt sie mit den richtigen Versionen.

> **⚠ Python 3.10 funktioniert NICHT mehr!** Der DevStack-Master-Branch (2026.2) verlangt `openstack_requirements` mit Python >= 3.11. Ein Downgrade auf Python 3.10 ist **nicht** möglich. Sie **müssen** Python 3.12 verwenden und die fehlenden Module vorab installieren.

---

## Schritt 5: Installation ausführen

```bash
./stack.sh
```

Dies dauert 30–60 Minuten. Eine erfolgreiche Ausführung endet mit einer Ausgabe ähnlich wie:

```
Horizon is now available at http://172.17.7.10/dashboard
Keystone is serving at http://172.17.7.10/identity/
The default users are: admin and demo
The password: secret
stack.sh completed in XXXX seconds.
```

> **⚠ Empfehlung für Ubuntu 24.04:** Der DevStack‑Master‑Branch (2026.2) sowie `stable/2025.2` haben **systematische Python‑3.12‑Inkompatibilitäten** auf Ubuntu 24.04 (Noble):
> - `ModuleNotFoundError: No module named 'neutron'`
> - `ModuleNotFoundError: No module named 'pyroute2'`
> - `ModuleNotFoundError: No module named 'oslo_service'`
> - `ImportError: cannot import name 'router_enable_snat' from neutron_lib`
> - `Neutron did not start`
> 
> **🔧 Empfohlene Lösung:** Verwenden Sie **Ubuntu 22.04 (Jammy)**. DevStack läuft auf Ubuntu 22.04 nativ und stabil, **ohne** jegliche Workarounds. Alle oben genannten Fehler sind Python‑3.12‑spezifisch und treten auf Ubuntu 22.04 (Python 3.10) nicht auf.
> 
> Falls Sie Ubuntu 24.04 weiterverwenden müssen, versuchen Sie den `stable/2026.1` Branch (statt master oder 2025.2):
> 
> ```bash
> # Vollständige Neuinstallation:
> sudo userdel -f stack 2>/dev/null; sudo rm -rf /opt/stack
> sudo useradd -s /bin/bash -d /opt/stack -m stack
> sudo chmod +x /opt/stack
> echo "stack ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/stack
> sudo -u stack -i
> git clone https://opendev.org/openstack/devstack -b stable/2026.1
> cd devstack
> HOST_IP=$(ip route get 1.1.1.1 | grep -oP 'src \K[\d.]+')
> cat > local.conf << EOF
> [[local|localrc]]
> HOST_IP=${HOST_IP}
> ADMIN_PASSWORD=secret
> DATABASE_PASSWORD=secret
> RABBIT_PASSWORD=secret
> SERVICE_PASSWORD=secret
> EOF
> pip install neutron pyroute2 oslo.service --break-system-packages
> sudo apt install -y uwsgi-plugin-python3 python3-oslo.config python3-oslo.service
> ./stack.sh
> ```

> **Wichtig für OpenTofu-Nutzer:** Für `tofu`-Befehle (`tofu init`, `tofu plan`, `tofu apply`) ist **kein** `source /opt/stack/devstack/openrc` nötig! OpenTofu liest alle OpenStack-Zugangsdaten direkt aus der `terraform.tfvars`-Datei. Das `source openrc` wird nur für die direkte Nutzung des `openstack`-CLI-Tools benötigt (z.B. `openstack network list`).

### Weitere häufige Fehler bei `./stack.sh`

| Fehler | Ursache | Lösung |
|--------|---------|--------|
| `ModuleNotFoundError: No module named 'neutron'` | Python 3.12 + OVN-Plugin Import vor Installation | `pip install neutron --break-system-packages` (siehe Schritt 4.5) |
| `ModuleNotFoundError: No module named 'pyroute2'` | Python 3.12 + Neutron Konfiguration benötigt pyroute2 vor Installation | `pip install pyroute2 --break-system-packages` (siehe Schritt 4.5) |
| `Neutron did not start` | uwsgi / Python 3.12 Inkompatibilität auf Ubuntu 24.04 | Siehe Schritt 5.1 unten |
| `Temporary failure in name resolution` | DNS nicht erreichbar | Siehe Schritt 4 — DNS-Troubleshooting |
| `git clone` schlägt fehl | Kein Internet / Proxy | Siehe Schritt 4 — Internet/DNS prüfen |
| `Permission denied` | Nicht als `stack`-Benutzer ausgeführt | `sudo -u stack -i` ausführen |
| `Error: Conflicting option string: --config-file` | Alte DevStack-Reste | `./clean.sh && ./unstack.sh` ausführen, dann neu starten |

---

### Schritt 5.1: Fix für "Neutron did not start" (Ubuntu 24.04)

Auf Ubuntu 24.04 mit Python 3.12 kann der Neutron-API-Service (uwsgi) nicht starten und `./stack.sh` bricht ab mit:

```
[ERROR] Neutron did not start
```

**Ursache:** Die uwsgi-Installation im DevStack-Venv ist nicht mit Python 3.12 kompatibel.

**Fix (als `stack`-Benutzer ausführen):**

```bash
# 1. uwsgi Python 3.12 Plugin systemweit installieren
sudo apt install -y uwsgi-plugin-python3

# 2. uwsgi mit --break-system-packages installieren (PEP 668)
pip install uwsgi --break-system-packages

# 3. DevStack-Cleanup ausführen (falls bereits fehlgeschlagen)
./clean.sh

# 4. Erneut starten
./stack.sh
```

**Falls der Fehler weiterhin auftritt**, prüfen Sie die Neutron-Logs:

```bash
sudo journalctl -u devstack@neutron-api.service --no-pager -n 50
```

Typische Log-Einträge bei diesem Problem:
- `!!! no internal routing support, rebuild with pcre support !!!`
- `unable to find "python3" plugin`
- `ModuleNotFoundError: No module named 'neutron'`

**Falls `./stack.sh` unterbrochen wurde und dpkg im defekten Zustand ist** (z.B. `debconf: DbDriver "config": … is locked`), führen Sie zuerst folgende Recovery-Befehle aus:

```bash
# dpkg-Locks entfernen
sudo killall dpkg apt apt-get 2>/dev/null
sudo rm -f /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/cache/apt/archives/lock
sudo rm -f /var/cache/debconf/config.dat /var/cache/debconf/config.dat-old /var/cache/debconf/templates.dat /var/cache/debconf/templates.dat-old /var/cache/debconf/passwords.dat

# MySQL stoppen und defekte Pakete entfernen
sudo systemctl stop mysql 2>/dev/null
sudo killall mysqld 2>/dev/null
sudo dpkg --configure -a --force-depends 2>/dev/null || true
sudo dpkg --purge --force-all mysql-server-8.0 mysql-server mysql-server-core-8.0 mysql-client-8.0 mysql-client-core-8.0 2>/dev/null
sudo apt --fix-broken install -y
sudo dpkg --configure -a
```

**Workaround bei hartnäckigen Fällen:** Erzwingen Sie die Verwendung von Python 3.10 (wie auf Ubuntu 22.04), indem Sie DevStack anweisen, ein Python 3.10 Venv zu erstellen:

```bash
# Python 3.10 aus dem deadsnakes PPA installieren
sudo apt install -y software-properties-common
sudo add-apt-repository -y ppa:deadsnakes/ppa
sudo apt update
sudo apt install -y python3.10 python3.10-dev python3.10-venv

# DevStack mit Python 3.10 ausführen
PYTHON3_VERSION=3.10 ./stack.sh
```

---

# AWS CLI Installation (Linux)

Diese Anleitung beschreibt die Installation der AWS CLI auf Linux-Systemen über das Snap-Paket.

> **Hinweis:** Das Snap-Paket hält die AWS CLI immer automatisch auf dem neuesten Stand. Es gibt keine eingebaute Unterstützung für die Auswahl bestimmter Minor-Versionen. Wenn Sie eine bestimmte Version der AWS CLI installieren müssen, verwenden Sie stattdessen den [Command Line Installer](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).

---

## Schritt 1: Snap installieren (falls nicht vorhanden)

Falls Ihre Linux-Plattform noch kein Snap installiert hat, installieren Sie Snap:

- Informationen zur Installation von Snap finden Sie unter [Installing the daemon](https://snapcraft.io/docs/installing-snapd) in der Snap-Dokumentation.
- Möglicherweise müssen Sie Ihr System neu starten, damit die PATH-Variablen korrekt aktualisiert werden.
- Überprüfen Sie, ob Snap korrekt installiert ist:

```bash
snap version
```

---

## Schritt 2: AWS CLI per Snap installieren

```bash
snap install aws-cli --classic
```

Abhängig von Ihren Berechtigungen müssen Sie möglicherweise `sudo` voranstellen:

```bash
sudo snap install aws-cli --classic
```

> **Hinweis:** Das Snap-Repository für die AWS CLI finden Sie auf der [aws-cli Seite](https://snapcraft.io/aws-cli) im Canonical Snapcraft Store.

---

## Schritt 3: Installation überprüfen

```bash
aws --version
```

Erwartete Ausgabe (Beispiel):

```
aws-cli/2.27.41 Python/3.11.6 Linux/5.10.205-195.807.amzn2.x86_64
```

Falls Sie einen Fehler erhalten, lesen Sie [Troubleshooting errors for the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-chap-troubleshooting.html).

---

## Schritt 4: AWS-Credentials konfigurieren

Kopieren Sie die Zugangsdaten aus der AWS-Konsole in `~/.aws/credentials`. Klicken Sie in der AWS-Konsole auf **"AWS CLI"** und wählen Sie **"Copy and paste the following into ~/.aws/credentials"**.

Erstellen Sie die Datei `~/.aws/credentials` mit folgendem Inhalt:

```ini
[default]
aws_access_key_id = IHRE_ACCESS_KEY_ID
aws_secret_access_key = IHR_SECRET_ACCESS_KEY
```

Ersetzen Sie `IHRE_ACCESS_KEY_ID` und `IHR_SECRET_ACCESS_KEY` mit den kopierten Werten aus der AWS-Konsole.

---

## Schritt 5: Konfiguration testen

```bash
aws sts get-caller-identity
```

Eine erfolgreiche Antwort zeigt Ihre AWS-Account-ID, User-ID und ARN an.

