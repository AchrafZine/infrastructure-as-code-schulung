# Kubernetes Cluster (K3s) — AWS Deployment mit OpenTofu

Diese OpenTofu-Konfiguration stellt eine **AWS EC2-Instanz** bereit und installiert darauf
automatisch einen **K3s Single-Node Kubernetes Cluster** — einschließlich automatischer
SSH-Schlüsselgenerierung und lokaler Kubeconfig-Konfiguration.

K3s ist eine leichtgewichtige, CNCF-zertifizierte Kubernetes-Distribution, die speziell für
einfache Installation und geringen Ressourcenverbrauch entwickelt wurde. Der Cluster ist nach
`tofu apply` vollständig einsatzbereit und kubectl-kompatibel.

---

## Architekturübersicht

```
Lokale Maschine (du)
┌───────────────────────────────────────────────────────────┐
│  courses/kubernetes-aws-deployen/                         │
│  ├── main.tf  (diese Konfiguration)                       │
│  ├── k8s-cluster-key.pem        ◄── automatisch generiert │
│  └── k8s-cluster-kubeconfig.yaml ◄── heruntergeladen      │
│                                                           │
│  ~/.kube/config  ◄── automatisch konfiguriert             │
└───────────────────────────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Erstellt Security Group, EC2, EIP
          │  2. Generiert SSH-Schlüsselpaar (RSA 4096)
          │  3. K3s wird via user_data installiert
          │  4. Wartet bis Node Ready
          │  5. Lädt Kubeconfig → ~/.kube/config
          ▼

Internet  ──► :6443  (kubectl / Kubernetes API)
          ──► :80    (Traefik HTTP Ingress)
          ──► :443   (Traefik HTTPS Ingress)
          ──► :30000–32767 (NodePort Services)

          ┌──────────────────────────────────────────────┐
          │  EC2-Instanz (Ubuntu 22.04 LTS)              │
          │  Elastic IP (statisch)                       │
          │                                              │
          │  K3s Single-Node Cluster                     │
          │  ┌────────────────────────────────────────┐  │
          │  │  Control Plane + Worker Node           │  │
          │  │                                        │  │
          │  │  kube-apiserver       :6443            │  │
          │  │  kube-scheduler                        │  │
          │  │  kube-controller-manager               │  │
          │  │  etcd (embedded)                       │  │
          │  │                                        │  │
          │  │  Traefik (Ingress)    :80 / :443       │  │
          │  │  CoreDNS                               │  │
          │  │  Flannel (CNI)                         │  │
          │  └────────────────────────────────────────┘  │
          └──────────────────────────────────────────────┘
```

### Erstellte AWS-Ressourcen

| Ressource            | Name                    | Zweck                                               |
|----------------------|-------------------------|-----------------------------------------------------|
| `aws_key_pair`       | `<instance_name>-key`   | Automatisch generiertes SSH-Schlüsselpaar (EC2)     |
| `aws_security_group` | `<instance_name>-sg`    | Firewall: öffnet Ports 22, 6443, 80, 443, 30000–32767 |
| `aws_instance`       | `<instance_name>`       | Ubuntu 22.04 EC2-Instanz mit K3s                    |
| `aws_eip`            | `<instance_name>-eip`   | Statische öffentliche IP (bleibt bei Neustarts)     |

> Das **AMI** wird automatisch ausgewählt — OpenTofu fragt AWS nach dem neuesten
> Ubuntu 22.04 LTS Image in der gewählten Region ab.
>
> Das **SSH-Schlüsselpaar** wird automatisch generiert (RSA 4096-bit).
> Der Private Key wird als `<instance_name>-key.pem` im aktuellen Verzeichnis gespeichert.
>
> Die **Kubeconfig** wird automatisch heruntergeladen, der Server auf die öffentliche EIP
> gesetzt und nach `~/.kube/config` geschrieben.

---

## Voraussetzungen

1. **OpenTofu** installiert → https://opentofu.org/docs/intro/install/
2. **kubectl** installiert → https://kubernetes.io/docs/tasks/tools/
   ```bash
   # Ubuntu/Debian
   sudo apt-get install -y kubectl
   # oder via snap
   sudo snap install kubectl --classic
   ```
3. **AWS-Zugangsdaten** konfiguriert (EC2 Full Access + EIP erforderlich):
   ```bash
   aws configure
   # oder Umgebungsvariablen exportieren:
   export AWS_ACCESS_KEY_ID="..."
   export AWS_SECRET_ACCESS_KEY="..."
   export AWS_DEFAULT_REGION="us-east-1"
   ```

Das war's — **keine manuelle SSH-Schlüsselerstellung und keine manuelle Kubeconfig-Konfiguration nötig**.

---

## Schnellstart

### 1 — Variablen konfigurieren

```bash
cp terraform.tfvars.example terraform.tfvars
```

Die Standardwerte in `terraform.tfvars.example` funktionieren direkt.
Die Datei muss nur bearbeitet werden, wenn Region, Instanzgröße oder K3s-Version geändert werden sollen.

```hcl
aws_region    = "us-east-1"
instance_type = "t3.medium"   # 2 vCPU, 4 GB RAM — empfohlenes Minimum
instance_name = "k8s-cluster"
environment   = "dev"
k3s_version   = ""            # leer = neueste stabile Version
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

1. Ein RSA 4096-bit Schlüsselpaar generieren und `k8s-cluster-key.pem` lokal speichern
2. Den Public Key in AWS registrieren
3. Die Security Group erstellen
4. Die EC2-Instanz starten — K3s wird via `user_data` im Hintergrund installiert
5. Die Elastic IP zuweisen
6. **Per SSH in die Instanz einloggen** und warten bis der K3s-Node `Ready` ist
7. Die Kubeconfig herunterladen und in `~/.kube/config` schreiben

Gesamtdauer: **~3–5 Minuten** (der Großteil entfällt auf K3s-Installation und Node-Start).

### 5 — Cluster verifizieren

```bash
kubectl get nodes
```

Erwartete Ausgabe:
```
NAME              STATUS   ROLES                  AGE   VERSION
ip-172-31-x-x     Ready    control-plane,master   2m    v1.29.x+k3s1
```

Alle System-Pods prüfen:
```bash
kubectl get pods -A
```

Erwartet: alle Pods im Zustand `Running` oder `Completed`.

---

## Outputs

OpenTofu gibt am Ende von `apply` folgende Informationen aus:

```
instance_id        = "i-0abc123..."
public_ip          = "3.94.x.x"
k8s_api_url        = "https://3.94.x.x:6443"
kubeconfig_path    = "./k8s-cluster-kubeconfig.yaml"
ssh_command        = "ssh -i ./k8s-cluster-key.pem ubuntu@3.94.x.x"
kubectl_get_nodes  = "kubectl get nodes"
```

Outputs jederzeit erneut ausgeben mit:
```bash
tofu output
```

---

## SSH-Zugang

Der Private Key wird automatisch im aktuellen Verzeichnis gespeichert:
```
./k8s-cluster-key.pem
```

Verbindung herstellen:
```bash
ssh -i ./k8s-cluster-key.pem ubuntu@<public_ip>
```

Nach dem Login steht `kubectl` direkt zur Verfügung:
```bash
# Auf der Instanz:
kubectl get nodes
kubectl get pods -A
sudo k3s kubectl get nodes   # alternative mit sudo
```

---

## Kubeconfig

Die Kubeconfig wird von OpenTofu automatisch:
1. Von der Instanz heruntergeladen
2. Mit der öffentlichen EIP als Server-Adresse konfiguriert
3. Als `./k8s-cluster-kubeconfig.yaml` im Modul-Verzeichnis gespeichert
4. Nach `~/.kube/config` kopiert (ein Backup der vorherigen Config wird als `~/.kube/config.bak` angelegt)

Der kubectl-Kontext trägt denselben Namen wie die Instanz (`k8s-cluster` per Standard).

Falls `~/.kube/config` mehrere Cluster enthält, Kontext wechseln mit:
```bash
# Aktiven Kontext anzeigen
kubectl config current-context

# Zu diesem Cluster wechseln
kubectl config use-context k8s-cluster

# Alle Kontexte anzeigen
kubectl config get-contexts
```

---

## Nützliche Kubectl-Befehle

```bash
# Node-Status prüfen
kubectl get nodes

# Alle Pods in allen Namespaces anzeigen
kubectl get pods -A

# Alle Ressourcen in allen Namespaces anzeigen
kubectl get all -A

# Node-Details (CPU, RAM, Betriebssystem)
kubectl describe node

# Namespace-Übersicht
kubectl get namespaces

# Traefik Ingress Controller prüfen
kubectl get pods -n kube-system -l app.kubernetes.io/name=traefik

# Cluster-Info
kubectl cluster-info
```

---

## Ersten Workload deployen

Nach erfolgreichem `tofu apply` kann sofort ein Pod deployed werden:

```bash
# Einen einfachen Nginx-Pod starten
kubectl run nginx --image=nginx --port=80

# Den Pod als NodePort-Service exposen
kubectl expose pod nginx --type=NodePort --port=80

# Service-Details abrufen (Port im 30000–32767-Bereich)
kubectl get service nginx

# Im Browser öffnen: http://<public_ip>:<nodeport>
```

---

## Erststart-Setup überwachen

Das K3s-Installationslog befindet sich unter `/var/log/user-data.log`:

```bash
# Vollständiges Log ausgeben
ssh -i ./k8s-cluster-key.pem ubuntu@<public_ip> 'sudo cat /var/log/user-data.log'

# In Echtzeit streamen
ssh -i ./k8s-cluster-key.pem ubuntu@<public_ip> 'sudo tail -f /var/log/user-data.log'
```

Erfolgreicher Abschluss:
```
=== K3s installation complete at <Datum> ===
```

K3s Service-Logs streamen:
```bash
ssh -i ./k8s-cluster-key.pem ubuntu@<public_ip> 'sudo journalctl -u k3s -f'
```

---

## Variablenreferenz

| Variable        | Standard       | Beschreibung                                                    |
|-----------------|----------------|-----------------------------------------------------------------|
| `aws_region`    | `us-east-1`    | AWS-Region für alle Ressourcen                                  |
| `instance_type` | `t3.medium`    | EC2-Instanztyp (4 GB RAM empfohlen)                             |
| `instance_name` | `k8s-cluster`  | Namens-Tag für Instanz + alle Ressourcen; auch kubectl-Kontext  |
| `environment`   | `dev`          | Umgebungs-Tag                                                   |
| `k3s_version`   | `""`           | K3s-Version (leer = neueste stabile, z. B. `v1.29.4+k3s1`)     |

---

## Netzwerk / Ports Übersicht

| Port          | Protokoll | Quelle    | Zweck                                          |
|---------------|-----------|-----------|------------------------------------------------|
| 22            | TCP       | 0.0.0.0/0 | SSH — OpenTofu-Provisioners und manueller Zugang |
| 6443          | TCP       | 0.0.0.0/0 | Kubernetes API Server (kubectl)                |
| 80            | TCP       | 0.0.0.0/0 | HTTP Ingress (Traefik)                         |
| 443           | TCP       | 0.0.0.0/0 | HTTPS Ingress (Traefik)                        |
| 30000–32767   | TCP       | 0.0.0.0/0 | Kubernetes NodePort Services                   |

> **Hinweis Sicherheit:** Für Produktionsumgebungen sollte Port 6443 und 22 auf bekannte
> IP-Adressen eingeschränkt werden (`cidr_blocks = ["<deine-ip>/32"]`).

---

## Abbau der Infrastruktur

```bash
tofu destroy
```

Beendet die EC2-Instanz, gibt die Elastic IP frei, löscht die Security Group
und entfernt das Key Pair aus AWS. Die lokalen Dateien `k8s-cluster-key.pem`
und `k8s-cluster-kubeconfig.yaml` bleiben erhalten.

> ⚠ Die `~/.kube/config` wird **nicht** automatisch bereinigt. Den Kontext nach
> `destroy` manuell entfernen:
> ```bash
> kubectl config delete-context k8s-cluster
> kubectl config delete-cluster k8s-cluster
> kubectl config delete-user k8s-cluster
> ```

---

## Dateistruktur

```
courses/kubernetes-aws-deployen/
├── main.tf                    # Provider, Key Pair, AMI-Lookup, SG, EC2, EIP, Kubeconfig-Provisioner
├── variables.tf               # Alle Input-Variablen mit Beschreibungen und Standardwerten
├── outputs.tf                 # Wichtigste Outputs: IP, API URL, Kubeconfig-Pfad, kubectl-Befehle
├── terraform.tfvars.example   # Vorlage — nach terraform.tfvars kopieren und anpassen
└── README.md                  # Diese Datei
```
