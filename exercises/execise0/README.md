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

