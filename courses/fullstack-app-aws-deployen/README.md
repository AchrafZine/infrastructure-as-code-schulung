# Fullstack App — AWS Deployment mit OpenTofu

Diese OpenTofu-Konfiguration stellt eine **AWS EC2-Instanz** bereit und deployt die
`simple-fullstack-app` vollautomatisch darauf — einschließlich der automatischen Generierung des SSH-Schlüsselpaars.

Die App ist eine Task-Management-Anwendung, bestehend aus drei Docker-Containern:

| Container  | Technologie         | Rolle                                                    |
|------------|---------------------|----------------------------------------------------------|
| `frontend` | Angular 17 + nginx  | Liefert die UI aus; leitet `/api/` an das Backend weiter |
| `backend`  | Node.js + Express   | REST API auf Port 3000                                   |
| `database` | PostgreSQL 15       | Speichert Tasks in einem benannten Docker Volume         |

---

## Architekturübersicht

```
Lokale Maschine (du)
┌───────────────────────────────────────────────────────┐
│  courses/fullstack-app-aws-deployen/                  │
│  ├── main.tf  (diese Konfiguration)                   │
│  └── fullstack-app-key.pem  ◄── automatisch generierter Private Key
└───────────────────────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Erstellt Security Group, EC2, EIP
          │  2. Generiert SSH-Schlüsselpaar
          │  3. Kopiert /home/junior/simple-fullstack-app → EC2
          │  4. Führt docker compose up --build aus
          ▼

Internet  ──►  :8080
               ┌──────────────────────────────────────────┐
               │  EC2-Instanz (Ubuntu 22.04 LTS)           │
               │  Elastic IP (statisch)                    │
               │                                           │
               │  Docker network: app-network              │
               │  ┌──────────┐   proxy /api/               │
               │  │ frontend │──────────────►              │
               │  │ nginx:80 │         ┌──────────┐        │
               │  └──────────┘         │ backend  │        │
               │  host port: 8080      │  :3000   │        │
               │                       └────┬─────┘        │
               │                            │              │
               │                       ┌────▼─────┐        │
               │                       │ database │        │
               │                       │  :5432   │        │
               │                       └──────────┘        │
               └──────────────────────────────────────────┘
```

### Erstellte AWS-Ressourcen

| Ressource            | Name                    | Zweck                                            |
|----------------------|-------------------------|--------------------------------------------------|
| `aws_key_pair`       | `<instance_name>-key`   | Automatisch generiertes SSH-Schlüsselpaar (EC2)  |
| `aws_security_group` | `<instance_name>-sg`    | Firewall: öffnet Ports 22, 80, 8080              |
| `aws_instance`       | `<instance_name>`       | Ubuntu 22.04 EC2-Instanz                         |
| `aws_eip`            | `<instance_name>-eip`   | Statische öffentliche IP (bleibt bei Neustarts)  |

> Das **AMI** wird automatisch ausgewählt — OpenTofu fragt AWS nach dem neuesten
> Ubuntu 22.04 LTS Image in der gewählten Region ab; kein manuelles AMI-Lookup nötig.
>
> Das **SSH-Schlüsselpaar** wird automatisch von OpenTofu generiert (RSA 4096-bit).
> Der Private Key wird als `<instance_name>-key.pem` im aktuellen Verzeichnis gespeichert.

---

## Voraussetzungen

1. **OpenTofu** installiert → https://opentofu.org/docs/intro/install/
2. **AWS-Zugangsdaten** konfiguriert (EC2 Full Access erforderlich):
   ```bash
   aws configure
   # oder Umgebungsvariablen exportieren:
   export AWS_ACCESS_KEY_ID="..."
   export AWS_SECRET_ACCESS_KEY="..."
   export AWS_DEFAULT_REGION="us-east-1"
   ```
3. **Die App-Quellen** lokal verfügbar unter `../../simple-fullstack-app`
   (standardmäßig bereits vorhanden, wenn das Projekt geklont wurde — das ist der Standardpfad).

Das war's — **keine manuelle SSH-Schlüsselerstellung nötig**.

---

## Schnellstart

### 1 — Variablen konfigurieren

```bash
cp terraform.tfvars.example terraform.tfvars
```

Die Standardwerte in `terraform.tfvars.example` funktionieren direkt für das Standard-Projektlayout.
Die Datei muss nur bearbeitet werden, wenn die AWS-Region, die Instanzgröße oder der App-Quellpfad geändert werden soll.

```hcl
aws_region      = "us-east-1"
instance_type   = "t3.small"      # 2 GB RAM — empfohlenes Minimum
instance_name   = "fullstack-app"
environment     = "production"
app_source_path = ""              # leer = ../../simple-fullstack-app verwenden
git_repo_url    = ""              # leer = von lokaler Maschine deployen
```

### 2 — OpenTofu initialisieren

Lädt die benötigten Provider herunter (AWS, TLS, local, null):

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

1. Ein RSA 4096-bit Schlüsselpaar generieren und `fullstack-app-key.pem` lokal speichern
2. Den Public Key in AWS registrieren
3. Die Security Group erstellen
4. Die EC2-Instanz starten (Ubuntu 22.04 + Docker wird via user_data installiert)
5. Die Elastic IP zuweisen
6. **Per SSH in die Instanz einloggen**, auf Docker warten, die App-Dateien kopieren und
   `docker compose up -d --build` ausführen

Gesamtdauer: **~5–10 Minuten** (der Großteil entfällt auf den Angular-Docker-Image-Build).

### 5 — App öffnen

OpenTofu gibt am Ende von apply die Outputs aus:

```
app_url          = "http://3.94.x.x:8080"
ssh_command      = "ssh -i ./fullstack-app-key.pem ubuntu@3.94.x.x"
private_key_path = "./fullstack-app-key.pem"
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
das `simple-fullstack-app`-Verzeichnis im Projekt-Root) per SSH File Provisioner auf die Instanz
und führt anschließend `docker compose up -d --build` aus.

Um einen anderen lokalen Pfad zu verwenden, `app_source_path` in `terraform.tfvars` setzen:
```hcl
app_source_path = "/pfad/zu/deiner/app"
```

### Option B — Deployment aus einem Git-Repository

`git_repo_url` auf eine nicht leere HTTPS-URL setzen:
```hcl
git_repo_url = "https://github.com/dein-username/simple-fullstack-app.git"
```

Die Instanz klont das Repository via `git clone` und führt `docker compose up -d --build` aus.
`app_source_path` wird ignoriert, wenn `git_repo_url` gesetzt ist.

---

## SSH-Zugang

Der Private Key wird automatisch im aktuellen Verzeichnis gespeichert unter:
```
./<instance_name>-key.pem
```

Verbindung herstellen mit:
```bash
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip>
```

Oder den fertigen Befehl aus `tofu output ssh_command` verwenden.

---

## Einzelne Services ausführen

Standardmäßig startet `docker compose up` alle drei Services (`database`, `backend`,
`frontend`). Jede Teilmenge lässt sich starten, stoppen, neu bauen oder verwalten.

### Nur einen Service starten (mit seinen Abhängigkeiten)

Docker Compose respektiert die in `docker-compose.yml` definierten `depends_on`-Beziehungen:

```bash
# Nur die Datenbank starten
sudo docker compose up -d database

# Backend starten — startet automatisch zuerst die Datenbank (depends_on)
sudo docker compose up -d backend

# Frontend starten — startet Backend + Datenbank in der richtigen Reihenfolge
sudo docker compose up -d frontend
```

> **Hinweis:** Das Flag `--no-deps` ermöglicht das Starten eines Services ohne seine Abhängigkeiten,
> wenn diese bereits laufen:
> ```bash
> sudo docker compose up -d --no-deps backend
> ```

### Einen einzelnen Service neu bauen und (neu) starten

Nach einer Änderung am Quellcode eines Services nur dieses Image neu bauen:

```bash
# Nur das Backend neu bauen und neustarten
sudo docker compose up -d --build backend

# Nur das Frontend neu bauen und neustarten (Angular-Build kann ~3 Min. dauern)
sudo docker compose up -d --build frontend
```

### Einen bestimmten Service stoppen (ohne die anderen zu beeinflussen)

```bash
sudo docker compose stop backend
sudo docker compose stop frontend
sudo docker compose stop database
```

### Einen bestimmten Service-Container entfernen (andere weiter laufen lassen)

```bash
sudo docker compose rm -f backend      # Backend-Container stoppen + entfernen
sudo docker compose up -d backend      # wieder hochfahren
```

### Einen einmaligen Befehl innerhalb eines Service-Containers ausführen

Nützlich zum Debuggen oder Ausführen von Datenbank-Migrationen:

```bash
# Eine Shell im Backend-Container öffnen
sudo docker compose exec backend sh

# Eine psql-Session im Datenbank-Container öffnen
sudo docker compose exec database psql -U user -d taskdb

# Einen einzelnen Befehl ausführen, ohne den Container zu betreten
sudo docker compose exec backend node -e "console.log('hello from backend')"
```

### Skalieren — mehrere Replicas eines zustandslosen Services ausführen

Frontend (nginx) und Backend (Node.js) sind zustandslos und können horizontal skaliert werden.
**Die Datenbank nicht skalieren** — PostgreSQL ist ohne zusätzliche Konfiguration nicht für
Multi-Instanz-Docker-Compose-Setups ausgelegt.

```bash
# 3 Backend-Instanzen ausführen (Load Balancing durch Dockers internen DNS)
sudo docker compose up -d --scale backend=3

# Auf 1 zurückskalieren
sudo docker compose up -d --scale backend=1
```

---

## Nützliche Befehle (nach SSH-Login auf der Instanz)

```bash
# Laufende Container anzeigen
sudo docker compose ps

# Logs aller Container verfolgen
sudo docker compose logs -f

# Logs eines bestimmten Containers verfolgen
sudo docker compose logs -f backend
sudo docker compose logs -f frontend
sudo docker compose logs -f database

# Einen einzelnen Service neustarten
sudo docker compose restart backend

# Alle Services stoppen
sudo docker compose down

# Stoppen und das Datenbank-Volume löschen (⚠ löscht alle Daten)
sudo docker compose down -v

# Nach einer Code-Änderung neu deployen
sudo docker compose up -d --build
```

---

## Erststart-Setup überwachen

Das Docker-Installationslog befindet sich unter `/var/log/user-data.log` auf der Instanz:

```bash
# Vollständiges Log ausgeben
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip> 'sudo cat /var/log/user-data.log'

# In Echtzeit streamen
ssh -i ./fullstack-app-key.pem ubuntu@<public_ip> 'sudo tail -f /var/log/user-data.log'
```

Erfolgreicher Abschluss wird so angezeigt:
```
=== Docker installation complete at <Datum> ===
```

---

## Variablenreferenz

| Variable          | Standard         | Beschreibung                                               |
|-------------------|------------------|------------------------------------------------------------|
| `aws_region`      | `us-east-1`      | AWS-Region für alle Ressourcen                             |
| `instance_type`   | `t3.small`       | EC2-Instanztyp (2 GB RAM empfohlen)                        |
| `instance_name`   | `fullstack-app`  | Namens-Tag für die Instanz und alle zugehörigen Ressourcen |
| `environment`     | `production`     | Umgebungs-Tag                                              |
| `app_source_path` | `""`             | Lokaler App-Pfad (leer = Standard-Geschwisterverzeichnis)  |
| `git_repo_url`    | `""`             | Git-URL (leer = von lokaler Maschine kopieren)             |

> **Hinweis zum Instance Type:** `t2.micro` (Free Tier, 1 GB RAM) kann beim Bauen des
> Angular-Docker-Images einen Speicherüberlauf verursachen. `t3.small` (2 GB) oder größer verwenden.

---

## Netzwerk / Ports Übersicht

| Port | Protokoll | Quelle    | Zweck                                               |
|------|-----------|-----------|-----------------------------------------------------|
| 22   | TCP       | 0.0.0.0/0 | SSH — verwendet von OpenTofu-Provisioners und dir   |
| 80   | TCP       | 0.0.0.0/0 | Standard HTTP (für zukünftige Verwendung reserviert)|
| 8080 | TCP       | 0.0.0.0/0 | Angular Frontend (Docker Compose Standard)          |

> Port **3000** (Backend) und **5432** (PostgreSQL) sind nur innerhalb des
> Docker-Bridge-Netzwerks erreichbar — sie werden **niemals** dem Internet exponiert.

---

## Abbau der Infrastruktur

```bash
tofu destroy
```

Beendet die EC2-Instanz, gibt die Elastic IP frei, löscht die Security Group
und entfernt das Key Pair aus AWS. Die lokale Datei `<instance_name>-key.pem` wird ebenfalls gelöscht.

> ⚠ Alle PostgreSQL-Daten, die im Docker Volume auf der Instanz gespeichert sind, gehen verloren.

---

## Dateistruktur

```
courses/fullstack-app-aws-deployen/
├── main.tf                    # Provider, Key Pair, AMI-Lookup, SG, EC2, EIP, Provisioners
├── variables.tf               # Alle Input-Variablen mit Beschreibungen und Standardwerten
├── outputs.tf                 # Wichtigste Outputs: IP, App URL, SSH Command, Key-Pfad
├── terraform.tfvars.example   # Vorlage — nach terraform.tfvars kopieren und anpassen
└── README.md                  # Diese Datei
```
