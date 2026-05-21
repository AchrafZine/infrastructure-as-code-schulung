 # Fullstack App — OpenStack Deployment mit OpenTofu

Diese OpenTofu-Konfiguration stellt eine **OpenStack-Instanz** bereit und deployt die
`simple-fullstack-app` vollautomatisch darauf — einschließlich der automatischen Generierung des SSH-Schlüsselpaars.

Die App ist eine Task-Management-Anwendung, bestehend aus drei Docker-Containern:

| Container  | Technologie         | Rolle                                                      |
|------------|---------------------|------------------------------------------------------------|
| `frontend` | Angular 17 + nginx  | Liefert die UI aus; leitet `/api/` an das Backend weiter   |
| `backend`  | Node.js + Express   | REST API auf Port 3000                                     |
| `database` | PostgreSQL 15       | Speichert Tasks in einem benannten Docker Volume           |

---

## Architekturübersicht

```
Lokale Maschine (du)
┌──────────────────────────────────────────┐
│  opentofu-openstack/fullstack-app/       │
│  ├── main.tf  (diese Konfiguration)      │
│  └── fullstack-app-key.pem  ◄── automatisch generierter Private Key
└──────────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Erstellt Security Group + Rules, Port, Floating IP, Instanz
          │  2. OpenStack generiert das SSH-Schlüsselpaar
          │  3. Kopiert /home/junior/simple-fullstack-app → Instanz
          │  4. Führt docker compose up --build aus
          ▼

Internet  ──►  :8080
               ┌──────────────────────────────────────────┐
               │  OpenStack-Instanz (Ubuntu 22.04 LTS)    │
               │  Floating IP (statische öffentliche Adresse) │
               │                                          │
               │  Docker network: app-network             │
               │  ┌──────────┐   proxy /api/              │
               │  │ frontend │──────────────►             │
               │  │ nginx:80 │         ┌──────────┐       │
               │  └──────────┘         │ backend  │       │
               │  host port: 8080      │  :3000   │       │
               │                       └────┬─────┘       │
               │                            │             │
               │                       ┌────▼─────┐       │
               │                       │ database │       │
               │                       │  :5432   │       │
               │                       └──────────┘       │
               └──────────────────────────────────────────┘
```

### Erstellte OpenStack-Ressourcen

| Ressource                                | Name                        | Zweck                                           |
|------------------------------------------|-----------------------------|-------------------------------------------------|
| `openstack_networking_secgroup_v2`       | `<instance_name>-sg`        | Firewall-Gruppe                                 |
| `openstack_networking_secgroup_rule_v2`  | ssh, http, app_port, icmp   | Öffnet Ports 22, 80, 8080; erlaubt ICMP         |
| `openstack_compute_keypair_v2`           | `<instance_name>-key`       | Automatisch generiertes SSH-Schlüsselpaar       |
| `openstack_networking_port_v2`           | `<instance_name>-port`      | Virtueller NIC mit zugewiesener Security Group  |
| `openstack_networking_floatingip_v2`     | —                           | Statische öffentliche IP, dem Port zugeordnet   |
| `openstack_compute_instance_v2`          | `<instance_name>`           | Ubuntu 22.04 Compute-Instanz                    |

> **Key pair:** OpenStack generiert das RSA-Schlüsselpaar serverseitig und gibt den
> Private Key zurück. Dieser wird als `<instance_name>-key.pem` im aktuellen Verzeichnis gespeichert.
>
> **Security Groups** werden auf **Port**-Ebene angewendet (nicht auf Instanz-Ebene)
> — dies ist das empfohlene Muster für den OpenStack-Provider v3.

---

## Unterschiede zur AWS-Version

| Feature            | AWS (`opentofu/fullstack-app`)      | OpenStack (dieses Modul)                           |
|--------------------|-------------------------------------|----------------------------------------------------|
| Key pair           | `tls_private_key` + `aws_key_pair`  | `openstack_compute_keypair_v2` (serverseitig)      |
| Public IP          | Elastic IP (`aws_eip`)              | Floating IP (`openstack_networking_floatingip_v2`) |
| Image-Auswahl      | Automatisch via `data "aws_ami"`    | Manuell per `image_id` (Glance UUID)               |
| Instanzgröße       | `instance_type` (z. B. `t3.small`) | `flavor_name` (z. B. `m1.small`)                   |
| Security Group     | Inline-Rules in einer Ressource     | Separate Rule-Ressourcen pro Port                  |
| Setup-Log-Pfad     | `/var/log/user-data.log`            | `/var/log/userdata.log`                            |

Die Deployment-Logik (Provisioners, `compose_services`, `app_source_path`,
`git_repo_url`) ist bei beiden Versionen **identisch**.

---

## Voraussetzungen

1. **OpenTofu** installiert:
   ```bash
   curl -fsSL https://get.opentofu.org/install-opentofu.sh | bash -s -- --install-method deb
   tofu version
   ```

2. **OpenStack-Umgebung erreichbar** — prüfe, ob die Keystone API antwortet:
   ```bash
   curl -s http://172.17.7.10/identity
   ```
   Du solltest eine JSON-Antwort erhalten. Falls nicht, überprüfe, ob dein OpenStack / DevStack läuft.

3. **OpenStack CLI** (optional, aber hilfreich zum Nachschlagen von IDs):
   ```bash
   pip install python-openstackclient
   # RC-Datei sourcen oder Zugangsdaten exportieren:
   export OS_AUTH_URL=http://172.17.7.10/identity
   export OS_USERNAME=demo
   export OS_PASSWORD=secret
   export OS_PROJECT_NAME=demo
   ```

4. **Die App-Quellen** lokal verfügbar unter `/home/junior/simple-fullstack-app`
   (standardmäßig bereits vorhanden im Projektlayout — das ist der Standardpfad).

Das war's — **keine manuelle SSH-Schlüsselerstellung nötig**.

---

## OpenStack-IDs herausfinden

Du benötigst `private_network_id` und `image_id` für deine Umgebung.

```bash
# Netzwerke auflisten — UUID des privaten Netzwerks kopieren
openstack network list

# Images auflisten — UUID des Ubuntu 22.04 Images kopieren
openstack image list

# Flavors auflisten — eines mit mindestens 2 GB RAM wählen
openstack flavor list
```

---

## Schnellstart

### 1 — Variablen konfigurieren

```bash
cd opentofu-openstack/fullstack-app
cp terraform.tfvars.example terraform.tfvars
```

`terraform.tfvars` mit deinen Werten bearbeiten:

```hcl
auth_url           = "http://172.17.7.10/identity"
os_username        = "demo"
os_password        = "secret"
os_project_name    = "demo"
private_network_id = "14af0ead-ae4d-4265-a82c-d4240dda3959"  # deine Netzwerk-UUID
image_id           = "c493d030-56c8-4626-9067-895338dab982"  # deine Ubuntu 22.04 UUID
flavor_name        = "m1.small"
instance_name      = "fullstack-app"
compose_services   = ""   # leer = alle Services starten
```

### 2 — OpenTofu initialisieren

Lädt den OpenStack-, local- und null-Provider herunter:

```bash
tofu init
```

### 3 — Änderungen in der Vorschau anzeigen

```bash
tofu plan
```

Es werden noch keine Änderungen angewendet — nur eine Vorschau der zu erstellenden Ressourcen.

### 4 — Deployment starten

```bash
tofu apply
```

Bei der Abfrage `yes` eingeben. OpenTofu wird:

1. Die Security Group und ihre 4 Rules erstellen (SSH, HTTP, 8080, ICMP)
2. Ein Schlüsselpaar generieren (OpenStack speichert den Public Key; Private Key wird lokal gespeichert)
3. Den Netzwerk-Port erstellen (mit zugewiesener Security Group)
4. Eine Floating IP reservieren und zuordnen
5. Die Ubuntu 22.04 Instanz starten (Docker wird via user_data installiert)
6. **Per SSH in die Instanz einloggen**, auf Docker warten, die App-Dateien kopieren und
   `docker compose up -d --build` ausführen

Gesamtdauer: **~5–10 Minuten** (der Großteil entfällt auf den Angular-Docker-Image-Build).

### 5 — App öffnen

OpenTofu gibt am Ende von apply die Outputs aus:

```
app_url          = "http://172.24.4.x:8080"
ssh_command      = "ssh -i ./fullstack-app-key.pem ubuntu@172.24.4.x"
private_key_path = "/home/junior/opentofu-openstack/fullstack-app/fullstack-app-key.pem"
```

`app_url` im Browser öffnen — der Angular Task Manager sollte laufen.

Outputs jederzeit erneut ausgeben mit:
```bash
tofu output
```

---

## App-Quelloptionen

### Option A — Deployment von der lokalen Maschine (Standard)

Standardmäßig kopiert OpenTofu `../../simple-fullstack-app` (d. h.
`/home/junior/simple-fullstack-app`) per SSH File Provisioner auf die Instanz
und führt anschließend `docker compose up -d --build` aus.

Um einen anderen lokalen Pfad zu verwenden, `app_source_path` in `terraform.tfvars` setzen:
```hcl
app_source_path = "/pfad/zu/deiner/app"
```

### Option B — Deployment aus einem Git-Repository

```hcl
git_repo_url = "https://github.com/dein-username/simple-fullstack-app.git"
```

Die Instanz klont das Repository via `git clone` und führt `docker compose up -d --build` aus.
`app_source_path` wird ignoriert, wenn `git_repo_url` gesetzt ist.

---

## Auszuführende Services auswählen

Standardmäßig werden alle drei Services gestartet. Mit `compose_services` lässt sich eine Teilmenge starten:

```hcl
compose_services = ""                          # alle Services (Standard)
compose_services = "database"                  # nur Datenbank
compose_services = "database backend"          # API-Stack, kein Frontend
compose_services = "database backend frontend" # expliziter Full Stack
```

Das Ändern dieses Werts und erneutes Ausführen von `tofu apply` löst den Deployment-Provisioner automatisch erneut aus.

---

## SSH-Zugang

Der Private Key wird automatisch gespeichert unter:
```
opentofu-openstack/fullstack-app/<instance_name>-key.pem
```

Verbindung herstellen mit:
```bash
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip>
```

> **Tipp:** Bei einer Neuinstallation der Instanz ändert sich der SSH-Host-Key.
> Den alten Eintrag vorher entfernen: `ssh-keygen -R <floating_ip>`

---

## Einzelne Services ausführen (nach SSH-Login)

```bash
# Nur einen Service starten (Abhängigkeiten starten automatisch)
sudo docker compose up -d database
sudo docker compose up -d backend       # startet zuerst database (depends_on)
sudo docker compose up -d frontend      # startet backend + database

# Ohne Abhängigkeiten starten (wenn diese bereits laufen)
sudo docker compose up -d --no-deps backend

# Einen einzelnen Service neu bauen und neustarten
sudo docker compose up -d --build backend
sudo docker compose up -d --build frontend

# Einen Service stoppen
sudo docker compose stop backend

# Eine Shell innerhalb eines Containers öffnen
sudo docker compose exec backend sh
sudo docker compose exec database psql -U user -d taskdb
```

---

## Nützliche Befehle (nach SSH-Login auf der Instanz)

```bash
# Alle laufenden Container anzeigen
sudo docker compose ps

# Logs verfolgen (alle Services)
sudo docker compose logs -f

# Logs eines einzelnen Services verfolgen
sudo docker compose logs -f backend
sudo docker compose logs -f frontend
sudo docker compose logs -f database

# Einen Service neustarten
sudo docker compose restart backend

# Alles stoppen
sudo docker compose down

# Stoppen und das Datenbank-Volume löschen (⚠ löscht alle Daten)
sudo docker compose down -v

# Nach einer Code-Änderung neu bauen und deployen
sudo docker compose up -d --build
```

---

## Erststart-Setup überwachen

Das Docker-Installationslog befindet sich unter `/var/log/userdata.log` auf der Instanz:

```bash
# Vollständiges Log ausgeben
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip> 'sudo cat /var/log/userdata.log'

# In Echtzeit streamen (nützlich während die Instanz noch startet)
ssh -i ./fullstack-app-key.pem ubuntu@<floating_ip> 'sudo tail -f /var/log/userdata.log'
```

Erfolgreicher Abschluss wird so angezeigt:
```
=== [<Datum>] Docker installation complete ===
```

---

## Variablenreferenz

| Variable             | Standard                       | Beschreibung                                              |
|----------------------|--------------------------------|-----------------------------------------------------------|
| `auth_url`           | `http://172.17.7.10/identity`  | Keystone-Authentifizierungs-URL                           |
| `os_username`        | `demo`                         | OpenStack-Benutzername                                    |
| `os_password`        | `secret`                       | OpenStack-Passwort *(sensitiv)*                           |
| `os_project_name`    | `demo`                         | OpenStack-Projekt- / Tenant-Name                          |
| `private_network_id` | *(DevStack UUID)*              | UUID des privaten Netzwerks für die Instanz               |
| `floating_ip_pool`   | `public`                       | Name des externen Netzwerks für die Floating IP           |
| `image_id`           | *(DevStack Ubuntu 22.04 UUID)* | Glance-Image-UUID zum Booten                              |
| `flavor_name`        | `m1.small`                     | Instanz-Flavor (≥ 2 GB RAM empfohlen)                     |
| `instance_name`      | `fullstack-app`                | Namens-Tag für alle zugehörigen Ressourcen                |
| `environment`        | `production`                   | Umgebungsbezeichnung in den Instanz-Metadaten             |
| `app_source_path`    | `""`                           | Lokaler App-Pfad (leer = Standard-Geschwisterverzeichnis) |
| `git_repo_url`       | `""`                           | Git-URL (leer = von lokaler Maschine kopieren)            |
| `compose_services`   | `""`                           | Zu startende Services (leer = alle drei)                  |

---

## Netzwerk / Ports Übersicht

| Port | Protokoll | Quelle    | Zweck                                               |
|------|-----------|-----------|-----------------------------------------------------|
| 22   | TCP       | 0.0.0.0/0 | SSH — verwendet von OpenTofu-Provisioners und dir   |
| 80   | TCP       | 0.0.0.0/0 | Standard HTTP (für zukünftige Verwendung reserviert)|
| 8080 | TCP       | 0.0.0.0/0 | Angular Frontend (Docker Compose Standard)          |
| ICMP | —         | 0.0.0.0/0 | Ping / Verbindungstest                              |

> Port **3000** (Backend) und **5432** (PostgreSQL) sind nur innerhalb des
> Docker-Bridge-Netzwerks erreichbar und werden **niemals** öffentlich exponiert.

---

## Abbau der Infrastruktur

```bash
tofu destroy
```

Entfernt alle OpenStack-Ressourcen: Instanz, Floating IP, Port, Security Group
und Key Pair. Die lokale Datei `<instance_name>-key.pem` wird ebenfalls gelöscht.

> ⚠ Alle PostgreSQL-Daten, die im Docker Volume auf der Instanz gespeichert sind, gehen verloren.

---

## Dateistruktur

```
opentofu-openstack/fullstack-app/
├── main.tf                    # Provider, SG, Key Pair, Port, FIP, Instanz, Provisioners
├── variables.tf               # Alle Input-Variablen mit Beschreibungen und Standardwerten
├── outputs.tf                 # Wichtigste Outputs: Floating IP, App URL, SSH Command, Key-Pfad
├── terraform.tfvars.example   # Vorlage — nach terraform.tfvars kopieren und anpassen
└── README.md                  # Diese Datei
```