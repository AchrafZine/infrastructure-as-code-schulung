# Übung 5: Infrastruktur härten

**Plattform:** AWS | **Tool:** OpenTofu | **Schwierigkeit:** Fortgeschritten

## Was wird gelernt?

Diese Übung zeigt, wie man eine EC2-Instanz vollautomatisch per Infrastructure as Code absichert. Drei Sicherheitsschichten werden übereinander geschichtet:

| Schicht | Technologie | Ebene |
|---------|-------------|-------|
| 1 | AWS Security Group | Cloud-Firewall |
| 2 | firewalld | OS-Firewall |
| 3 | Fail2Ban | Brute-Force-Schutz |

## Ordnerstruktur

```
exercise5_haertung_infra/
├── README.md                          ← diese Datei
├── aufgabe/
│   └── aufgabe5_haertung_infra.tex    ← Aufgabenblatt (LaTeX)
├── code/
│   └── main.tf                        ← Startpunkt für die eigene Lösung
└── musterloesung/
    └── musterloesung5_haertung_infra.tex  ← Musterlösung (LaTeX, erst nach Versuch ansehen!)
```

## Voraussetzungen

- Übung 1 (AWS EC2 Hello World) abgeschlossen
- OpenTofu installiert: `tofu --version`
- AWS Academy Learner Lab aktiv und Credentials gesetzt

## Schnellstart

```bash
cd exercises/exercise5_haertung_infra/code
tofu init
tofu apply
```

Nach ca. 2 Minuten (Cloud-Init braucht Zeit) verbinden:

```bash
# Der fertige SSH-Befehl wird von tofu apply ausgegeben, z.B.:
ssh -p 2222 -i ./iac-schulung-key.pem ec2-user@<INSTANCE_IP>
```

Am Ende unbedingt aufräumen:

```bash
tofu destroy
```

## Was macht der Code?

### `tls_private_key` + `aws_key_pair` + `local_file`
Generiert automatisch ein RSA-4096-Schlüsselpaar. Der öffentliche Schlüssel wird in AWS hinterlegt, der private Schlüssel lokal als `iac-schulung-key.pem` gespeichert. Kein manuelles `ssh-keygen` nötig.

### `aws_security_group`
Cloud-seitige Firewall nach dem Prinzip **Deny All – Allow Specific**. Nur Port 2222 (SSH) und 443 (HTTPS) sind eingehend erlaubt. Port 22 (Standard-SSH) ist bewusst geschlossen.

### `aws_instance` mit `user_data`
Das `user_data`-Skript wird einmalig beim ersten Start als root ausgeführt (via cloud-init) und erledigt:

1. **SSH-Härtung** – Root-Login und Passwort-Auth deaktiviert, Port auf 2222 geändert
2. **firewalld** – OS-Firewall mit Default-Zone `drop`, nur Ports 2222 und 443 offen
3. **Fail2Ban** – Sperrt IPs nach 5 Fehlversuchen für 1 Stunde
4. **dnf-automatic** – Automatische Sicherheitsupdates

> **Hinweis:** UFW ist auf Amazon Linux 2023 nicht verfügbar. Diese Lösung verwendet deshalb `firewalld`, das auf AL2023 vorinstalliert ist und denselben Zweck erfüllt.

## Verifikation auf der VM

```bash
# firewalld-Regeln prüfen
sudo firewall-cmd --list-all
# Erwartet: target: DROP, ports: 2222/tcp 443/tcp

# Fail2Ban-Status prüfen
sudo fail2ban-client status sshd

# Härtungs-Log prüfen
cat /var/log/hardening.log
# Erwartet: Haertung abgeschlossen!

# Cloud-Init-Log bei Problemen
cat /var/log/cloud-init-output.log
```

## Häufige Probleme

| Problem | Ursache | Lösung |
|---------|---------|--------|
| `Connection refused` auf Port 2222 | Cloud-Init noch nicht fertig | 2 Minuten warten |
| `Permission denied (publickey)` | Key-Berechtigungen falsch | `chmod 400 iac-schulung-key.pem` |
| `InvalidKeyPair.Duplicate` | Key-Name schon in AWS vorhanden | `tofu destroy` zuerst |
| Fail2Ban inaktiv | Installationsfehler | `cat /var/log/cloud-init-output.log` prüfen |
