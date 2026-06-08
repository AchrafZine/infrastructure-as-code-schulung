# Infrastructure-as-Code Schulung  
Repository für das Studienprojekt *Infrastructure as Code* (IaC), basierend auf OpenTofu/Terraform, AWS und OpenStack.  
Dieses Projekt dient als praktische Grundlage für eine Schulung des Fraunhofer IESE zur Automatisierung, Strukturierung und Absicherung von Infrastruktur mittels IaC.

## Projektziele
- Aufbau einer modularen IaC-Codebasis mit OpenTofu/Terraform  
- Bereitstellung einer Standard- und gehärteten Infrastruktur  
- Unterstützung sowohl auf **AWS** als auch **OpenStack**  
- Integration einer CI/CD-Pipeline  
- Bereitstellung einer verständlichen Dokumentation für Schulungsteilnehmer  

---

# Installation & Setup Guidelines

## Schnellstart

Die vollständigen Installationsanleitungen für alle benötigten Tools finden Sie in der zentralen Setup-Dokumentation:

➡️ **[Setup-Dokumentation: OpenTofu, OpenStack (DevStack) & AWS CLI](exercises/exercise0-setup/musterloesung/README.md)**

Diese enthält:
- **OpenTofu** — Installation auf Debian/Ubuntu
- **OpenStack via DevStack** — Komplette Einrichtung inkl. DNS/Netzwerk-Troubleshooting
- **AWS CLI** — Installation per Snap und Credentials-Konfiguration

---

## Repository klonen & SSH einrichten

Diese Anleitung hilft dir, das Repository zu klonen und per SSH ohne Passworteingabe zu pushen/pullen.

Repository:  
`git clone git@gitlab.rlp.net:inf3915/infrastructure-as-code-schulung.git`

---

### 1. Voraussetzungen
- Git installiert  
- GitLab-Account mit Zugriff auf das Repo  
- SSH-Key vorhanden **oder** du erzeugst einen neuen  

---

### 2. SSH-Key einrichten (für passwortloses Push/Pull)

#### 2.1 **Falls du bereits einen SSH-Key hast**
- Prüfen, ob ein SSH-Key existiert:
    ```bash
    ls ~/.ssh/id_*.pub
    ```

- Anzeigen und kopieren:
    ```bash
    cat ~/.ssh/id_rsa.pub
    ```

- Gehe zu GitLab → **User Settings** → **SSH Keys** (https://gitlab.rlp.net/-/user_settings/ssh_keys)

- Füge deinen vorhandenen Key ein und speichere.


***

#### 2.2 **Falls du noch keinen SSH-Key hast**

- Neuen Key erzeugen:
    ```bash
    ssh-keygen -t ed25519 -C "your.email@example.com"
    ```
- SSH-Agent starten:
    ```bash
    eval "$(ssh-agent -s)"
    ```
- Key hinzufügen:
    ```bash
    ssh-add ~/.ssh/id_ed25519
    ```
- Public Key anzeigen und kopieren:
    ```bash
    cat ~/.ssh/id_ed25519.pub
    ```
- Gehe zu GitLab → **User Settings** → **SSH Keys** (https://gitlab.rlp.net/-/user_settings/ssh_keys)

### 3. Testen, ob SSH korrekt funktioniert

```bash
ssh -T git@gitlab.rlp.net
```

Wenn alles funktioniert, erscheint eine Willkommensmeldung von GitLab.

### 4. Repository klonen

```bash
git clone git@gitlab.rlp.net:inf3915/infrastructure-as-code-schulung.git
```

### 5. Git konfigurieren

Setze deinen Namen und deine E-Mail:

```bash
git config --global user.name "Vorname Nachname"
git config --global user.email "your.email@example.com"
```

# Kontakt & Hinweise

Dieses Repository ist Teil eines studentischen Projekts der Hochschule Worms.  
Für interne Teamfragen bitte Issues im GitLab verwenden.
