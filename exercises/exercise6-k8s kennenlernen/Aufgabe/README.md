# **K8s \- Kubernetes kennenlernen**

## **Voraussetzungen**

Für diese Übung wird ein lokales Kubernetes-Cluster mit Minikube verwendet.

### **Benötigte Software**

| Software | Zweck |
| :---- | :---- |
| Kubernetes-Cluster ( z.B.Docker Desktop oder Docker Engine, Minikube, Kind, K3s oder EKS) | Container Runtime / Hypervisor |
| kubectl | Kubernetes CLI |
| Minikube | Lokales Kubernetes-Cluster |
| Git | Klonen des GitLab-Repositories |

## 

## **Installation der Voraussetzungen**

### **1\. Docker installieren**

Minikube benötigt einen Treiber. Die einfachste Lösung ist Docker.

#### **Windows**

* **Voraussetzungen:** Windows 10 oder Windows 11, WSL2 aktiviert, Virtualisierung im BIOS aktiviert  
* **Installation:** [Docker Desktop Download](https://www.docker.com/products/docker-desktop/)  
* **Prüfen:** docker version (in PowerShell)  
* *Hinweise:* Administratorrechte nötig, oft Neustart erforderlich. Bei WSL2-Problemen: wsl \--install

#### 

#### **Linux (Ubuntu/Debian)**

sudo apt update  
sudo apt install docker.io \-y  
sudo systemctl enable docker  
sudo systemctl start docker  
sudo usermod \-aG docker $USER \# Danach neu anmelden

**Prüfen:** docker version

#### **macOS**

* **Installation:** [Docker Desktop Download](https://www.docker.com/products/docker-desktop/)  
* **Prüfen:** docker version

### **2\. kubectl installieren**

kubectl ist das Kommandozeilenwerkzeug für Kubernetes.

#### **Windows**

* **Chocolatey:** choco install kubernetes-cli \-y (Administrator-PowerShell)  
* **Winget:** winget install Kubernetes.kubectl

#### **Linux**

curl \-LO "\[https://dl.k8s.io/release/$\](https://dl.k8s.io/release/$)(curl \-L \-s \[https://dl.k8s.io/release/stable.txt\](https://dl.k8s.io/release/stable.txt))/bin/linux/amd64/kubectl"  
chmod \+x kubectl  
sudo mv kubectl /usr/local/bin/

#### **macOS**

* **Homebrew:** brew install kubectl

**Prüfen (Alle OS):** kubectl version \--client

### **3\. Minikube installieren**

Minikube erzeugt ein lokales Kubernetes-Cluster.

#### **Windows**

* **Chocolatey:** choco install minikube \-y  
* **Winget:** winget install Kubernetes.minikube

#### 

#### 

#### **Linux**

curl \-LO \[https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64\](https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64)  
sudo install minikube-linux-amd64 /usr/local/bin/minikube

#### **macOS**

* **Homebrew:** brew install minikube

**Prüfen (Alle OS):** minikube version

