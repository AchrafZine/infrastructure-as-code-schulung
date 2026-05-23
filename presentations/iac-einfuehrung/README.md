# IaC Einfuehrung -- LaTeX Beamer Praesentation

Diese Praesentation wurde mit LaTeX Beamer erstellt und behandelt die Einfuehrung in Infrastructure as Code (IaC).

## Inhalt

| Folie | Thema |
|-------|-------|
| 1  | Titelfolie |
| 2  | Agenda |
| 3  | Was ist Infrastructure as Code? |
| 4  | Traditionell vs. IaC |
| 5  | Vorteile von IaC |
| 6  | Bekannte IaC-Tools (Terraform, OpenTofu, Pulumi, Ansible) |
| 7  | Warum OpenTofu? |
| 8  | OpenTofu Grundlagen: Provider |
| 9  | OpenTofu Grundlagen: Ressource |
| 10 | OpenTofu Grundlagen: State |
| 11 | CLI-Workflow (init, plan, apply, destroy) |
| 12 | Praxisbeispiel: main.tf Datei |
| 13 | AWS Credentials konfigurieren |
| 14 | Schritt-fuer-Schritt Deployment |
| 15 | Zusammenfassung |
| 16 | Referenzen & Links |

## Voraussetzungen

### Linux / macOS

```bash
# Ubuntu / Debian
sudo apt-get install texlive-full

# macOS mit Homebrew
brew install --cask mactex
```

### Windows

- [MiKTeX](https://miktex.org/download) herunterladen und installieren
- Oder [TeX Live](https://tug.org/texlive/)

## Praesentation kompilieren

### Methode 1: pdflatex (empfohlen)

```bash
pdflatex iac_einfuehrung.tex
pdflatex iac_einfuehrung.tex
```

> Zweimal ausfuehren damit alle Referenzen korrekt aufgeloest werden.

### Methode 2: latexmk (automatisch)

```bash
latexmk -pdf iac_einfuehrung.tex
```

### Methode 3: Online (kein LaTeX noetig)

Die `.tex` Datei auf [Overleaf](https://www.overleaf.com) hochladen und dort kompilieren.

## Ausgabe

Nach dem Kompilieren wird eine `iac_einfuehrung.pdf` Datei erstellt.

## Aufraumen (temporaere Dateien loeschen)

```bash
latexmk -c
```

Oder manuell:

```bash
rm -f *.aux *.log *.nav *.out *.snm *.toc *.fls *.fdb_latexmk
```

## Struktur

```
.
├── iac_einfuehrung.tex   # LaTeX Quellcode
├── iac_einfuehrung.pdf   # Kompiliertes PDF (nach Kompilierung)
└── README.md             # Diese Datei
```

## Anpassen

- **Farben aendern:** Die `\definecolor` Befehle am Anfang der .tex Datei
- **Neue Folie hinzufuegen:** `\begin{frame}{Titel}...\end{frame}` Block einfuegen
- **Sprache aendern:** `\usepackage[ngerman]{babel}` durch gewuenschte Sprache ersetzen

## Lizenz

Dieses Dokument wurde im Rahmen der IaC-Schulung 2026 erstellt.
