# mint-qr-scan

Liest QR-Codes mit der Laptop-Kamera oder aus PDF- und Bilddateien und bietet das Passende an:

| Inhalt | Angebot |
|---|---|
| Link | im Browser öffnen oder kopieren |
| GiroCode (Überweisung) | Felder einzeln in den Verlauf von CopyQ legen |
| WLAN-Code | direkt verbinden oder Passwort kopieren |
| sonstiger Text | kopieren |

## Bedienung

- `Ctrl+Super+Q`: kleines Kamerafenster unten rechts. Code in das grüne Quadrat halten, Esc bricht ab.
- `qr-scan.sh DATEI`: PDF oder Bild lesen. In Nemo auch per Rechtsklick „QR-Code auslesen“. Bei mehreren Codes erscheint eine Auswahl.

Kopiert wird nur auf Knopfdruck. Es läuft kein Hintergrunddienst.

## Einrichten

Für Linux Mint / Ubuntu. Als normaler Benutzer, ohne sudo:

```bash
git clone https://github.com/panjamo/mint-qr-scan.git
cd mint-qr-scan
./install.sh --pruefen   # zeigt nur, was fehlt
./install.sh             # richtet ein
```

Das Skript fragt, bevor es Pakete installiert, und lässt sich beliebig oft ausführen. Vorhandene andere Dateien
legt es als `.vorher` beiseite. Was von Hand zu tun bleibt, steht am Ende der Ausgabe.

## Anpassen

`QR_KAMERA=/dev/video1` wählt eine andere Kamera, `QR_BREITE=640` ein breiteres Vorschaufenster (sonst 480).

Installiert werden Verknüpfungen in dieses Repo: Den Ordner also behalten und Änderungen hier machen, sie wirken sofort.

## Lizenz

[MIT](LICENSE)

---

Entstanden mit [Claude Code](https://claude.com/claude-code). `einrichten.sh` enthält die Funktionen von `install.sh` und ist in allen
meinen Repos gleich.
