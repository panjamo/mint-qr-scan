# qr-scan

QR-Codes lesen und dann im Browser öffnen oder kopieren.

- `qr-scan.sh`: Kamera (`Ctrl+Super+Q`), Fenster unten rechts
- `qr-scan.sh DATEI`: PDF oder Bild, auch per Rechtsklick in Nemo oder im Double Commander

GiroCodes lassen sich feldweise in den CopyQ-Verlauf legen, WLAN-Codes direkt verbinden (NetworkManager).
Kopiert wird nur auf Knopfdruck, weil CopyQ bei Videolinks sonst sofort mpv startet (`clip-mpv.sh` in `linux-werkzeuge`).

## Einrichten

```
./install.sh --pruefen   # zeigt nur, was fehlt
./install.sh             # richtet ein, fragt vor sudo und vor dem Einschalten von Timern
```

Beliebig oft ausführbar. Vorhandene andere Dateien werden als `.vorher` beiseitegelegt. Passwörter und Schlüssel
sind nie im Repo; was von Hand nötig ist, steht am Ende der Ausgabe. `einrichten.sh` enthält die gemeinsamen
Funktionen und ist in allen Repos gleich.

## Aufbau

- `bin/` → `~/.local/bin/`
- `config/qr-scan.nemo_action` → `~/.local/share/nemo/actions/` (Vorlage)

Änderungen immer hier machen, nicht die Verknüpfungen ersetzen (z. B. mit `sed -i`). Sie wirken sofort.
`.desktop`-Dateien sind Vorlagen (`@HOME@`): nach Änderungen `./install.sh` ausführen.

## Geschichte

Entstanden mit Claude Code. Die Commits vor dem 25.12.2026 sind nachträglich aus alten Sessions wiederhergestellt; Zwischenstände innerhalb weniger Minuten sind zusammengefasst.
