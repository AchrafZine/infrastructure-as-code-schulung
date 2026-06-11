```markdown
# Übung 5: Infrastruktur härten  
**SSH-Härtung, Firewall & Fail2Ban mit OpenTofu**  
**Plattform:** AWS | **Tool:** OpenTofu | **Schwierigkeit:** Fortgeschritten

## Was diese Übung macht

Diese Konfiguration stellt eine gehärtete EC2-Instanz bereit, bei der mehrere Sicherheitsmaßnahmen automatisch beim Start angewendet werden:

- **SSH-Härtung**: Root-Login deaktiviert, Passwort-Authentifizierung aus, SSH-Port auf **2222** geändert
- **AWS Security Group**: Nach dem Prinzip **Deny All – Allow Specific** (nur Port 2222 und 443 erlaubt)
- **UFW-Firewall** (OS-Ebene): Zweite Verteidigungslinie zusätzlich zur Cloud-Firewall
- **Fail2Ban**: Automatische Sperrung von IPs nach mehreren fehlgeschlagenen SSH-Login-Versuchen
- **Automatische Sicherheitsupdates**

### Architektur-Übersicht

| Komponente              | Konfiguration                          | Erreichbar von Internet? |
|-------------------------|----------------------------------------|---------------------------|
| **EC2-Instanz**         | Amazon Linux 2023, gehärtet            | Ja (nur über Port 2222)  |
| **Security Group**      | Nur SSH 2222 + HTTPS 443               | -                         |
| **UFW**                 | Default Deny Incoming, Allow 2222/443 | -                         |
| **Fail2Ban**            | Jail für SSH (Port 2222)               | -                         |
| **SSH-Key**             | Automatisch generiert (`iac-schulung-key.pem`) | -                    |

**Sicherheitsgewinn**:  
Port 22 ist komplett blockiert. Brute-Force-Angriffe werden durch Fail2Ban erschwert. Auch bei Umgehung der Security Group greift noch UFW.

## Lernziele

- Gehärtete EC2-Instanzen per Infrastructure as Code bereitstellen
- Security Groups nach Least-Privilege-Prinzip konfigurieren
- Betriebssystemseitige Härtung mit Cloud-Init automatisieren
- UFW und Fail2Ban in der Praxis einsetzen
- Unterschied zwischen Cloud-Firewall und Host-Firewall verstehen

## Voraussetzungen

- Übung 1 (Hello World) erfolgreich abgeschlossen
- OpenTofu installiert (`tofu --version`)
- Zugang zum AWS Academy Learner Lab
- Eigenes SSH-Schlüsselpaar vorhanden (`~/.ssh/id_ed25519.pub`)

## Ordnerstruktur

```bash
exercises/exercise5/
├── main.tf
├── variables.tf          # (optional)
├── outputs.tf            # (optional, aber empfohlen)
└── README.md
```

## Vor dem Deployment

```bash
cd exercises/exercise5
```

Stelle sicher, dass keine alten Ressourcen mit gleichem Namen existieren (z. B. `iac-schulung-key`).

## Deployment

```bash
tofu init
tofu apply -auto-approve
```

Nach dem `apply` zeigt OpenTofu die wichtigen Outputs an (IP-Adresse und fertiger SSH-Befehl).

**Warte ca. 2–3 Minuten**, bis Cloud-Init die Härtung abgeschlossen hat.

## Testbefehle & Verifikation

### ✅ Erfolgreiche Tests

```bash
# 1. SSH-Verbindung über den neuen Port (mit generiertem Key)
ssh -p 2222 -i iac-schulung-key.pem ec2-user@$(tofu output -raw instance_ip)

# 2. SSH-Befehl direkt aus den Outputs kopieren
$(tofu output -raw ssh_command)
```

```bash
# Auf der Instanz (nach erfolgreichem SSH):
sudo ufw status verbose
sudo fail2ban-client status sshd
cat /var/log/hardening.log
```

**Erwartete Ausgaben:**
- UFW zeigt `2222/tcp ALLOW` und `443/tcp ALLOW`
- Fail2Ban zeigt aktiven `sshd`-Jail
- `Haertung abgeschlossen!`

### ❌ Tests die fehlschlagen müssen (Sicherheit!)

```bash
# SSH auf Standard-Port 22 → muss fehlschlagen
ssh ec2-user@$(tofu output -raw instance_ip)
# Erwartet: Connection refused
```

## Clean Up

```bash
tofu destroy -auto-approve
rm -f iac-schulung-key.pem
```

## Wichtige Outputs

| Output              | Beschreibung                              |
|---------------------|-------------------------------------------|
| `instance_ip`       | Öffentliche IP der Instanz                |
| `ssh_command`       | Fertiger SSH-Befehl (Port 2222)           |
| `private_key_path`  | Pfad zum generierten Private Key          |

## Häufige Probleme & Lösungen

- **Connection refused auf Port 2222**: Cloud-Init läuft noch → 2–3 Minuten warten
- **Permission denied (publickey)**: Falscher Key oder Key nicht in AWS registriert
- **UFW/Fail2Ban nicht aktiv**: `cat /var/log/cloud-init-output.log` auf der Instanz prüfen
- **Key schon vorhanden**: `tofu destroy` zuerst ausführen oder Key-Namen ändern

## Akzeptanzkriterien

- [ ] `main.tf` enthält Key Pair, Security Group, EC2 mit `user_data` und Outputs
- [ ] Security Group lässt **nur** Port 2222 und 443 zu
- [ ] SSH funktioniert auf Port 2222, Port 22 ist blockiert
- [ ] UFW ist aktiv und zeigt korrekte Regeln
- [ ] Fail2Ban ist aktiv mit Jail für Port 2222
- [ ] `tofu destroy` entfernt alle Ressourcen sauber

---

**Viel Erfolg bei der Härtung!**  
Diese Maßnahmen sind Best Practices für produktive Umgebungen.

---

*Erstellt für die IaC-Schulung 2026*
```