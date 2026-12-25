#!/bin/bash
# Richtet dieses Repo auf dem Rechner ein. --pruefen zeigt nur, was fehlt. Siehe README.md.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
. "$REPO/einrichten.sh"
optionen "$@"

pakete python3-gi gir1.2-gtk-3.0 gir1.2-gstreamer-1.0 gstreamer1.0-gtk3 gstreamer1.0-plugins-good \
       'libzbar0t64|libzbar0' poppler-utils python3-pil zenity xclip libnotify-bin network-manager
command -v copyq >/dev/null || echo "  Hinweis: ohne CopyQ landen GiroCode-Felder nicht im Verlauf"
ordner "$REPO"
[ -d "$HOME/.local/share/nemo" ] || command -v nemo >/dev/null &&
    erzeuge "$REPO/config/qr-scan.nemo_action" "$HOME/.local/share/nemo/actions/qr-scan.nemo_action"
kuerzel "QR-Code scannen" "$BIN/qr-scan.sh" '<Primary><Super>q'
von_hand "Double Commander: Rechtsklick-Aktion „QR-Code auslesen“ mit $BIN/qr-scan.sh anlegen (Dateizuordnungen)"
fertig
