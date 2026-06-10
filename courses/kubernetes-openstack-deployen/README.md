# Kubernetes Cluster (K3s) — OpenStack Deployment mit OpenTofu

Diese OpenTofu-Konfiguration stellt eine **OpenStack-VM** bereit und installiert darauf
automatisch einen **K3s Single-Node Kubernetes Cluster** — einschließlich automatischer
SSH-Schlüsselgenerierung, DNS-Fix für die DevStack-Umgebung und lokaler
Kubeconfig-Konfiguration.

K3s ist eine leichtgewichtige, CNCF-zertifizierte Kubernetes-Distribution, die speziell für
einfache Installation und geringen Ressourcenverbrauch entwickelt wurde. Der Cluster ist nach
`tofu apply` vollständig einsatzbereit und kubectl-kompatibel.

---

## Architekturübersicht

```
Lokale Maschine / DevStack-Host (du)
┌───────────────────────────────────────────────────────────┐
│  courses/kubernetes-openstack-deployen/                   │
│  ├── main.tf  (diese Konfiguration)                       │
│  ├── k8s-cluster-key.pem                ◄── auto-generiert│
│  ├── k8s-cluster-kubeconfig.yaml        ◄── Floating IP   │
│  └── k8s-cluster-kubeconfig-remote.yaml ◄── DevStack-Host │
│                                                           │
│  ~/.kube/config  ◄── automatisch konfiguriert (Floating IP)│
└───────────────────────────────────────────────────────────┘
          │
          │  tofu apply
          │  1. Erstellt Security Group + Regeln, Port, Floating IP, Instanz
          │  2. OpenTofu generiert SSH-Schlüsselpaar
          │  3. DNS-Fix + K3s-Installation via remote-exec (live sichtbar)
          │  4. Wartet bis Node Ready
          │  5. Lädt Kubeconfig (2 Varianten) → ~/.kube/config
          │  6. Setzt DNAT-Regeln für Erreichbarkeit vom Hochschulnetz
          ▼

DevStack-Host  ──► https://172.24.4.x:6443  (kubectl, direkt)
Hochschulnetz  ──► https://172.17.7.10:6443 (kubectl, via DNAT)
               ──► :80 / :443   (Traefik Ingress)
               ──► :30000–32767 (NodePort Services)

               ┌──────────────────────────────────────────────┐
               │  OpenStack-Instanz (Ubuntu 22.04 LTS)        │
               │  Floating IP: 172.24.4.x (intern)            │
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

> **Hinweis zu den URLs:**
> - `https://172.24.4.x:6443` — die OpenStack Floating IP, nur vom DevStack-Host erreichbar (Standard-Kubeconfig `kubeconfig_path`)
> - `https://172.17.7.10:6443` — die DevStack-Host-IP, von jeder Maschine im Hochschulnetz erreichbar dank DNAT (Kubeconfig `kubeconfig_remote_path`)
>
> Beide Adressen sind als TLS-SAN im K3s-API-Server-Zertifikat hinterlegt — `kubectl` funktioniert mit beiden Kubeconfigs ohne Zertifikatsfehler.

### Erstellte OpenStack-Ressourcen

| Ressource                                | Name                         | Zweck                                                  |
|-------------------------------------------|-----------------------------|---------------------------------------------------------|
| `openstack_networking_secgroup_v2`        | `<instance_name>-sg`        | Firewall-Gruppe                                          |
| `openstack_networking_secgroup_rule_v2`   | ssh, k8s_api, http, https, nodeport, icmp | Öffnet 22, 6443, 80, 443, 30000–32767; erlaubt ICMP |
| `openstack_compute_keypair_v2`            | `<instance_name>-key`       | Automatisch generiertes SSH-Schlüsselpaar               |
| `openstack_networking_port_v2`            | `<instance_name>-port`      | Virtuelle NIC mit angewendeter Security Group           |
| `openstack_networking_floatingip_v2`      | —                            | Statische IP, an den Port gebunden                      |
| `openstack_compute_instance_v2`           | `<instance_name>`           | Ubuntu 22.04 Compute-Instanz mit K3s                    |

---

## Voraussetzungen

Diese Konfiguration setzt eine laufende DevStack-Installation voraus. Falls DevStack noch
nicht eingerichtet ist, folge der vollständigen Anleitung:

➡️ **[Setup-Dokumentation: OpenTofu, OpenStack (DevStack) & AWS CLI](../../exercises/exercise0-setup/musterloesung/README.md)**

➡️ **[fullstack-app-openstack-deployen — Part 1: Prerequisites](../fullstack-app-openstack-deployen/README.md#part-1--prerequisites-everything-to-do-before-tofu-init)**
für die ausführliche Schritt-für-Schritt-Einrichtung (DevStack-Installation, Ubuntu-Image
hochladen, UUIDs sammeln).

Wenn die `fullstack-app-openstack-deployen`-Konfiguration bereits funktioniert, sind alle
Voraussetzungen erfüllt — dieselben UUIDs (`private_network_id`, `image_id`) können
wiederverwendet werden.

Zusätzlich wird **kubectl** lokal benötigt:
```bash
sudo apt-get install -y kubectl
# oder via snap
sudo snap install kubectl --classic
```

> ℹ **Kein `source openrc` nötig für OpenTofu** — alle Zugangsdaten werden direkt aus
> `terraform.tfvars` gelesen.

---

## Schnellstart

### 1 — Variablen konfigurieren

```bash
cp terraform.tfvars.example terraform.tfvars
```

Die Beispielwerte entsprechen der Standard-DevStack-Umgebung dieser Schulung. Bei Bedarf
anpassen (z. B. eigene `private_network_id` / `image_id` aus `openstack network list` /
`openstack image list`):

```hcl
private_network_id = "e6d94312-db7a-4d3a-aae5-3a1d22a5ca2e"
image_id            = "9cf7c406-d5f4-4bd9-b741-796eed884f09"
flavor_name         = "m1.small"
instance_name       = "k8s-cluster"
environment         = "dev"
k3s_version         = ""              # leer = neueste stabile Version
devstack_host_ip    = "172.17.7.10"
```

### 2 — OpenTofu initialisieren

```bash
tofu init
```

### 3 — Änderungen in der Vorschau anzeigen

```bash
tofu plan
```

### 4 — Deployment starten

```bash
tofu apply
```

Bei der Abfrage `yes` eingeben (oder `-auto-approve`). OpenTofu wird:

1. Die Security Group mit 6 Regeln erstellen (SSH, K8s-API, HTTP, HTTPS, NodePort, ICMP)
2. Ein SSH-Schlüsselpaar generieren (privater Key lokal gespeichert)
3. Den Netzwerk-Port + Floating IP erstellen und zuweisen
4. Die Ubuntu-22.04-Instanz starten
5. **Per SSH einloggen**, DNS reparieren, K3s installieren — alle Ausgaben live sichtbar
6. Warten, bis der Node `Ready` ist
7. Die Kubeconfig (2 Varianten) herunterladen und `~/.kube/config` schreiben
8. DNAT-Regeln setzen, damit der Cluster vom Hochschulnetz erreichbar ist

Gesamtdauer: **~3–6 Minuten**.

### 5 — Cluster verifizieren

```bash
kubectl get nodes
```

Erwartete Ausgabe:
```
NAME      STATUS   ROLES                  AGE   VERSION
k8s-cluster   Ready    control-plane,master   1m    v1.29.x+k3s1
```

Alle System-Pods prüfen:
```bash
kubectl get pods -A
```

Erwartet: alle Pods im Zustand `Running` oder `Completed`.

---

## Outputs

```
floating_ip            = "172.24.4.x"
k8s_api_url            = "https://172.24.4.x:6443"
k8s_api_url_remote     = "https://172.17.7.10:6443"
kubeconfig_path        = "./k8s-cluster-kubeconfig.yaml"
kubeconfig_remote_path = "./k8s-cluster-kubeconfig-remote.yaml"
ssh_command            = "ssh -i ./k8s-cluster-key.pem ubuntu@172.24.4.x"
kubectl_get_nodes      = "kubectl get nodes"
```

Outputs jederzeit erneut ausgeben:
```bash
tofu output
```

---

## Kubeconfig — zwei Varianten

| Datei                                  | Server-Adresse        | Verwendung                                      |
|-----------------------------------------|------------------------|--------------------------------------------------|
| `k8s-cluster-kubeconfig.yaml`            | Floating IP (172.24.4.x) | Direkt auf dem DevStack-Host (auch nach `~/.kube/config` geschrieben) |
| `k8s-cluster-kubeconfig-remote.yaml`     | DevStack-Host-IP (172.17.7.10) | Von jeder Maschine im Hochschulnetz, via DNAT |

Standardmäßig wird die **Floating-IP-Variante** nach `~/.kube/config` geschrieben (ein Backup
der vorherigen Datei wird als `~/.kube/config.bak` angelegt) — `kubectl` funktioniert damit
sofort auf dem DevStack-Host.

Für Zugriff von einem anderen Rechner im Hochschulnetz die Remote-Variante verwenden:
```bash
export KUBECONFIG=./k8s-cluster-kubeconfig-remote.yaml
kubectl get nodes
```

Kontexte verwalten:
```bash
kubectl config get-contexts
kubectl config use-context k8s-cluster
kubectl config current-context
```

---

## SSH-Zugang

```bash
ssh -i ./k8s-cluster-key.pem ubuntu@<floating_ip>
```

> Bei Neuerstellung der Instanz ändert sich der SSH-Host-Key.
> Alten Eintrag zuerst entfernen: `ssh-keygen -R <floating_ip>`

Nach dem Login steht `kubectl` direkt zur Verfügung:
```bash
kubectl get nodes
sudo k3s kubectl get nodes   # Alternative mit sudo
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

# Traefik Ingress Controller prüfen
kubectl get pods -n kube-system -l app.kubernetes.io/name=traefik

# Cluster-Info
kubectl cluster-info
```

---

## Ersten Workload deployen

```bash
# Einen einfachen Nginx-Pod starten
kubectl run nginx --image=nginx --port=80

# Als NodePort-Service exposen
kubectl expose pod nginx --type=NodePort --port=80

# Service-Details abrufen (Port im 30000–32767-Bereich)
kubectl get service nginx

# Erreichbar über:
# - DevStack-Host:        http://172.24.4.x:<nodeport>
# - Hochschulnetz (DNAT):  http://172.17.7.10:<nodeport>
```

---

## Installations-Logs überwachen

K3s-Installation und Node-Status werden während `tofu apply` live im Terminal ausgegeben
(remote-exec). Für spätere Diagnose:

```bash
# K3s Service-Logs streamen
ssh -i ./k8s-cluster-key.pem ubuntu@<floating_ip> 'sudo journalctl -u k3s -f'

# K3s Status prüfen
ssh -i ./k8s-cluster-key.pem ubuntu@<floating_ip> 'sudo systemctl status k3s'
```

---

## Variablenreferenz

| Variable               | Standard                        | Beschreibung                                                |
|-------------------------|----------------------------------|---------------------------------------------------------------|
| `auth_url`              | `http://172.17.7.10/identity`   | Keystone-Authentifizierungs-URL                               |
| `os_username`           | `demo`                           | OpenStack-Benutzername                                        |
| `os_password`           | `secret`                         | OpenStack-Passwort *(sensitive)*                              |
| `os_project_name`       | `demo`                           | OpenStack-Projekt (Tenant)                                    |
| `os_user_domain_id`     | `default`                        | Keystone-v3-Benutzer-Domain                                   |
| `os_project_domain_id`  | `default`                        | Keystone-v3-Projekt-Domain                                    |
| `os_region_name`        | `RegionOne`                      | OpenStack-Region                                              |
| `private_network_id`    | *(DevStack-UUID)*                | UUID des privaten Netzwerks                                   |
| `floating_ip_pool`      | `public`                         | Externes Netzwerk für Floating-IP-Zuweisung                   |
| `image_id`               | *(DevStack Ubuntu-22.04-UUID)*   | Glance-Image-UUID                                             |
| `flavor_name`           | `m1.small`                       | Instanz-Flavor (≥ 2 GB RAM empfohlen)                         |
| `instance_name`         | `k8s-cluster`                    | Name für alle Ressourcen; auch kubectl-Kontextname            |
| `environment`           | `dev`                            | Umgebungs-Label in den Instanz-Metadaten                      |
| `k3s_version`           | `""`                             | K3s-Version (leer = neueste stabile, z. B. `v1.29.4+k3s1`)   |
| `devstack_host_ip`      | `172.17.7.10`                    | DevStack-Host-IP für DNAT + TLS-SAN                           |

---

## Netzwerk / Ports Übersicht

| Port          | Protokoll | Quelle    | Zweck                                          |
|---------------|-----------|-----------|------------------------------------------------|
| 22            | TCP       | 0.0.0.0/0 | SSH — OpenTofu-Provisioners und manueller Zugang |
| 6443          | TCP       | 0.0.0.0/0 | Kubernetes API Server (kubectl)                |
| 80            | TCP       | 0.0.0.0/0 | HTTP Ingress (Traefik)                         |
| 443           | TCP       | 0.0.0.0/0 | HTTPS Ingress (Traefik)                        |
| 30000–32767   | TCP       | 0.0.0.0/0 | Kubernetes NodePort Services                   |
| ICMP          | —         | 0.0.0.0/0 | Ping / Konnektivitätstest                      |

> **Hinweis Sicherheit:** Für Produktionsumgebungen sollte Port 6443 und 22 auf bekannte
> IP-Adressen eingeschränkt werden (`remote_ip_prefix = "<deine-ip>/32"`).

---

## Abbau der Infrastruktur

```bash
tofu destroy
```

Entfernt alle OpenStack-Ressourcen: Instanz, Floating IP, Port, Security Group und
Key Pair. Die lokalen Dateien `k8s-cluster-key.pem`, `k8s-cluster-kubeconfig.yaml` und
`k8s-cluster-kubeconfig-remote.yaml` bleiben erhalten. Die DNAT-iptables-Regeln auf dem
DevStack-Host werden **nicht** automatisch entfernt.

> ⚠ Die `~/.kube/config` wird **nicht** automatisch bereinigt. Kontext nach `destroy`
> manuell entfernen:
> ```bash
> kubectl config delete-context k8s-cluster
> kubectl config delete-cluster k8s-cluster
> kubectl config delete-user k8s-cluster
> ```
>
> DNAT-Regeln manuell entfernen:
> ```bash
> sudo iptables-save | grep -E "DNAT.*(dpt:6443|dpt:80 |dpt:443 |dpts:30000:32767)" \
>   | sed 's/^-A/-D/' | while read rule; do sudo iptables -t nat $rule; done
> ```

---

## Dateistruktur

```
courses/kubernetes-openstack-deployen/
├── main.tf                    # Provider, SG-Regeln, Key Pair, Port, FIP, Instanz, K3s-Provisioner
├── variables.tf               # Alle Input-Variablen mit Beschreibungen und Standardwerten
├── outputs.tf                 # Wichtigste Outputs: IPs, API-URLs, Kubeconfig-Pfade, kubectl-Befehle
├── terraform.tfvars.example   # Vorlage — nach terraform.tfvars kopieren und anpassen
└── README.md                  # Diese Datei
```
