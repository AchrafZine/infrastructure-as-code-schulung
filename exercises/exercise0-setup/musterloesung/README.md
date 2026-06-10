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

> **⚠ Ubuntu-Versionsanforderung:** DevStack unterstützt nur **Ubuntu 24.04 (Noble)** einwandfrei.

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

## Schritt 4: Installation ausführen

```bash
./stack.sh
```

Dies dauert 15–40 Minuten. Eine erfolgreiche Ausführung endet mit einer Ausgabe ähnlich wie:

```
Horizon is now available at http://172.17.7.10/dashboard
Keystone is serving at http://172.17.7.10/identity/
The default users are: admin and demo
The password: secret
stack.sh completed in XXXX seconds.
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

