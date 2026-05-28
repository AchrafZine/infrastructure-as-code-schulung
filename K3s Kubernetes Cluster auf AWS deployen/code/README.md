# K3s Cluster — AWS Deployment mit OpenTofu

Diese OpenTofu-Konfiguration stellt eine **AWS EC2-Instanz** bereit und installiert
einen **K3s Single-Node Kubernetes Cluster** vollautomatisch darauf — einschließlich
der automatischen Generierung des SSH-Schlüsselpaars und der lokalen Kubeconfig.

---

## Architekturübersicht

```
Lokale Maschine (du)
┌──────────────────────────────────────┐
│  kubernetes/aws/                     │
│  ├── main.tf                         │
│  ├── variables.tf                    │
│  ├── outputs.tf                      │
│  └── k3s-node-key.pem  ◄── automatisch generierter Private Key
│                                      │
│  ~/.kube/config  ◄── automatisch gespeicherte Kubeconfig
└──────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Erstellt Security Group, EC2, EIP
          │  2. Generiert SSH-Schlüsselpaar
          │  3. Installiert K3s via user_data
          │  4. Speichert Kubeconfig in ~/.kube/config
          ▼

Internet  ──►  :6443 (Kubernetes API)
               ┌──────────────────────────────────────────┐
               │  EC2-Instanz (Ubuntu 22.04 LTS)           │
               │  Elastic IP (statisch)                    │
               │                                           │
               │  ┌─────────────────────────────────────┐  │
               │  │  K3s Single-Node Cluster             │  │
               │  │                                     │  │
               │  │  - API Server    :6443              │  │
               │  │  - Scheduler                        │  │
               │  │  - Controller Manager               │  │
               │  │  - etcd (embedded)                  │  │
               │  │  - kubelet                          │  │
               │  │  - containerd (runtime)             │  │
               │  └─────────────────────────────────────┘  │
               └──────────────────────────────────────────┘
```

### Erstellte AWS-Ressourcen

| Ressource            | Name                  | Zweck                                           |
|----------------------|-----------------------|-------------------------------------------------|
| `aws_key_pair`       | `k3s-node-key`        | Automatisch generiertes SSH-Schlüsselpaar       |
| `aws_security_group` | `k3s-node-sg`         | Firewall: öffnet Ports 22, 6443, 80, 443        |
| `aws_instance`       | `k3s-node`            | Ubuntu 22.04 EC2-Instanz mit K3s                |
| `aws_eip`            | `k3s-node-eip`        | Statische öffentliche IP (bleibt bei Neustarts) |

> Das **AMI** wird automatisch ausgewählt — OpenTofu fragt AWS nach dem neuesten
> Ubuntu 22.04 LTS Image in der gewählten Region ab.
>
> Das **SSH-Schlüsselpaar** wird automatisch generiert (RSA 4096-bit).
> Der Private Key wird als `k3s-node-key.pem` im aktuellen Verzeichnis gespeichert.

---

## Voraussetzungen

1. **OpenTofu** installiert → https://opentofu.org/docs/intro/install/
2. **kubectl** installiert → https://kubernetes.io/docs/tasks/tools/
3. **AWS-Zugangsdaten** konfiguriert (EC2 Full Access erforderlich):
   ```bash
   aws configure
   # oder Umgebungsvariablen exportieren:
   export AWS_ACCESS_KEY_ID="..."
   export AWS_SECRET_ACCESS_KEY="..."
   export AWS_DEFAULT_REGION="eu-west-1"
   ```

Das war's — **keine manuelle SSH-Schlüsselerstellung oder Kubeconfig-Konfiguration nötig**.

---

## Schnellstart

### 1 — In das Verzeichnis wechseln

```bash
cd kubernetes/aws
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

Noch keine Änderungen — nur eine Vorschau der zu erstellenden Ressourcen.

### 4 — Deployment starten

```bash
tofu apply
```

Bei der Abfrage `yes` eingeben. OpenTofu wird:

1. Ein RSA 4096-bit Schlüsselpaar generieren und `k3s-node-key.pem` lokal speichern
2. Den Public Key in AWS registrieren
3. Die Security Group erstellen
4. Die EC2-Instanz starten — K3s wird automatisch via `user_data` installiert
5. Die Elastic IP zuweisen
6. Per SSH warten bis der Node `Ready` ist
7. Die Kubeconfig nach `~/.kube/config` kopieren (mit der öffentlichen IP)

Gesamtdauer: **~3–5 Minuten**.

### 5 — Cluster verifizieren

```bash
kubectl get nodes
```

Erwartete Ausgabe:
```
NAME        STATUS   ROLES                  AGE   VERSION
k3s-node    Ready    control-plane,master   2m    v1.x.x+k3s1
```

Outputs jederzeit erneut ausgeben mit:
```bash
tofu output
```

---

## SSH-Zugang

Der Private Key wird automatisch gespeichert unter:
```
kubernetes/aws/k3s-node-key.pem
```

Verbindung herstellen mit:
```bash
ssh -i ./k3s-node-key.pem ubuntu@<public_ip>
```

Oder den fertigen Befehl aus `tofu output ssh_command` verwenden.

---

## Nützliche Befehle (lokal)

```bash
# Node-Status prüfen
kubectl get nodes

# Alle Ressourcen im Cluster anzeigen
kubectl get all --all-namespaces

# Kubeconfig manuell neu laden (falls nötig)
export KUBECONFIG=~/.kube/config
```

## Nützliche Befehle (nach SSH-Login auf der Instanz)

```bash
# K3s Service-Status prüfen
sudo systemctl status k3s

# K3s Logs verfolgen
sudo journalctl -u k3s -f

# Node-Status direkt auf der Instanz prüfen
sudo k3s kubectl get nodes

# K3s Installationslog lesen
sudo cat /var/log/user-data.log
```

---

## Erststart-Setup überwachen

Das K3s Installationslog befindet sich unter `/var/log/user-data.log` auf der Instanz:

```bash
# Vollständiges Log ausgeben
ssh -i ./k3s-node-key.pem ubuntu@<public_ip> 'sudo cat /var/log/user-data.log'

# In Echtzeit streamen
ssh -i ./k3s-node-key.pem ubuntu@<public_ip> 'sudo tail -f /var/log/user-data.log'
```

Erfolgreicher Abschluss wird so angezeigt:
```
=== K3s node is Ready at <Datum> ===
```

---

## Variablenreferenz

| Variable        | Standard      | Beschreibung                                               |
|-----------------|---------------|------------------------------------------------------------|
| `aws_region`    | `eu-west-1`   | AWS-Region für alle Ressourcen                             |
| `instance_type` | `t3.medium`   | EC2-Instanztyp (4 GB RAM empfohlen für K3s)                |
| `instance_name` | `k3s-node`    | Namens-Tag für die Instanz und alle zugehörigen Ressourcen |
| `environment`   | `dev`         | Umgebungs-Tag                                              |

> **Hinweis zum Instance Type:** `t3.medium` (2 vCPU, 4 GB RAM) ist das empfohlene Minimum
> für einen stabilen K3s-Cluster mit laufenden Workloads.

---

## Netzwerk / Ports Übersicht

| Port | Protokoll | Quelle    | Zweck                                          |
|------|-----------|-----------|------------------------------------------------|
| 22   | TCP       | 0.0.0.0/0 | SSH — verwendet von OpenTofu-Provisioners      |
| 6443 | TCP       | 0.0.0.0/0 | Kubernetes API Server — verwendet von kubectl  |
| 80   | TCP       | 0.0.0.0/0 | HTTP — für zukünftige Ingress-Ressourcen       |
| 443  | TCP       | 0.0.0.0/0 | HTTPS — für zukünftige TLS Ingress-Ressourcen  |

---

## Abbau der Infrastruktur

```bash
tofu destroy
```

Beendet die EC2-Instanz, gibt die Elastic IP frei, löscht die Security Group
und entfernt das Key Pair aus AWS.

> ⚠ Die lokale Kubeconfig unter `~/.kube/config` wird nicht automatisch entfernt.

---

## Dateistruktur

```
kubernetes/aws/
├── main.tf        # Provider, Key Pair, AMI-Lookup, SG, EC2, EIP, Kubeconfig
├── variables.tf   # Alle Input-Variablen mit Beschreibungen und Standardwerten
├── outputs.tf     # Wichtigste Outputs: IP, SSH Command, kubectl-Befehle
└── README.md      # Diese Datei
```
