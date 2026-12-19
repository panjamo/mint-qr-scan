#!/bin/bash
# QR-Code lesen, dann fragen: im Browser öffnen oder kopieren.
#   qr-scan.sh          Laptop-Kamera (Ctrl+Super+Q); Fenster schließt sich nach
#                       dem ersten erkannten Code
#   qr-scan.sh DATEI    PDF oder Bild (Nemo: Rechtsklick "QR-Code auslesen");
#                       bei mehreren Codes erscheint eine Auswahlliste
# Kein Hintergrundprozess. Braucht: qr-kamera.py, libzbar0t64, poppler-utils, python3-pil
#
# Kopiert wird nur auf Knopfdruck, weil CopyQ bei YouTube-/Mediathek-Links im
# Clipboard sofort mpv startet (siehe clip-mpv.sh).

TITEL="QR-Scanner"
GERAET="${QR_KAMERA:-/dev/video0}"

fehler() { zenity --error --no-markup --title="$TITEL" --width=400 --text="$1" 2>/dev/null; exit 1; }

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

# Liest Bilddateien und gibt alle QR-Codes NUL-getrennt als UTF-8 aus. Direkt
# über libzbar, weil zbarimg mit -Sbinary mehrere Codes ohne Trenner ausgibt.
codes_lesen() {
    python3 -I - "$@" <<'PY'
import ctypes as C, sys
from PIL import Image, ImageOps
z = C.CDLL("libzbar.so.0")
def f(name, res, *args):
    fn = getattr(z, "zbar_" + name); fn.restype = res; fn.argtypes = args; return fn
P, I, U = C.c_void_p, C.c_int, C.c_uint
scanner = f("image_scanner_create", P)()
config = f("image_scanner_set_config", I, P, I, I, I)
config(scanner, 0, 0, 0)    # alle Codearten aus
config(scanner, 64, 0, 1)   # QR-Code an
config(scanner, 64, 4, 1)   # binary: Rohbytes, Zeichensatz nicht raten
create = f("image_create", P)
destroy = f("image_destroy", None, P)
fmt = f("image_set_format", None, P, C.c_ulong)
size = f("image_set_size", None, P, U, U)
data = f("image_set_data", None, P, P, C.c_ulong, P)
scan = f("scan_image", I, P, P)
first = f("image_first_symbol", P, P)
nxt = f("symbol_next", P, P)
sdata = f("symbol_get_data", P, P)
slen = f("symbol_get_data_length", U, P)
gesehen = set()
for name in sys.argv[1:]:
    im = Image.open(name)
    im = ImageOps.exif_transpose(im)
    if im.mode in ("P", "LA", "PA", "RGBA"):   # Transparenz auf Weiß
        im = im.convert("RGBA")
        weiss = Image.new("RGBA", im.size, "white")
        im = Image.alpha_composite(weiss, im)
    im = im.convert("L")
    raw = im.tobytes()
    img = create()
    fmt(img, int.from_bytes(b"Y800", "little"))
    size(img, *im.size)
    data(img, C.cast(C.c_char_p(raw), P), len(raw), None)
    scan(scanner, img)
    sym = first(img)
    while sym:
        b = C.string_at(sdata(sym), slen(sym))
        try:
            t = b.decode("utf-8")
        except UnicodeDecodeError:
            t = b.decode("cp1252", "replace")
        t = t.replace("\0", "")
        if t and t not in gesehen:
            gesehen.add(t)
            sys.stdout.buffer.write(t.encode() + b"\0")
        sym = nxt(sym)
    destroy(img)
PY
}

datei_scannen() {
    local datei name dpi i wahl zeile codes=() liste=()
    datei=$(realpath -- "$1")
    name=${datei##*/}
    [[ -f $datei && -r $datei ]] || fehler "Datei nicht lesbar: $1"

    if [[ $(file -b --mime-type -- "$datei") == application/pdf ]]; then
        # Erst schnell, bei sehr kleinen Codes noch einmal feiner. Max. 50 Seiten.
        for dpi in 200 400; do
            rm -f "$tmp"/seite*
            pdftoppm -r $dpi -gray -l 50 -- "$datei" "$tmp/seite" 2>"$tmp/log"
            compgen -G "$tmp/seite*" >/dev/null ||
                fehler "PDF konnte nicht gelesen werden (Passwortschutz?): $name"$'\n\n'"$(head -c 400 "$tmp/log")"
            codes_lesen "$tmp"/seite* >"$tmp/codes" 2>"$tmp/log" ||
                fehler "Fehler beim Auslesen: $name"$'\n\n'"$(tail -n 1 "$tmp/log")"
            [[ -s $tmp/codes ]] && break
        done
    else
        codes_lesen "$datei" >"$tmp/codes" 2>"$tmp/log" ||
            fehler "Datei konnte nicht als Bild gelesen werden: $name"$'\n\n'"$(tail -n 1 "$tmp/log")"
    fi

    mapfile -d '' -t codes <"$tmp/codes"
    case ${#codes[@]} in
        0) fehler "Kein QR-Code gefunden in: $name" ;;
        1) text=${codes[0]} ;;
        *)
            for i in "${!codes[@]}"; do
                zeile=${codes[i]//[$'\r\n']/ }
                liste+=("$i" "${zeile:0:100}")
            done
            wahl=$(zenity --list --title="$TITEL" --width=600 --height=300 \
                --text="Mehrere QR-Codes gefunden. Welcher?" --column=Nr --column=Inhalt \
                --hide-column=1 --print-column=1 "${liste[@]}" 2>/dev/null) || exit 0
            [[ $wahl =~ ^[0-9]+$ ]] || exit 0
            text=${codes[wahl]}
            ;;
    esac
}

kamera_scannen() {
    [[ -e $GERAET ]] || fehler "Keine Kamera gefunden ($GERAET)."

    # Zweiter Tastendruck, während schon ein Scan läuft: nichts tun
    exec 9>"${XDG_RUNTIME_DIR:-$HOME/.cache}/qr-scan.lock"
    flock -n 9 || exit 0

    log="$tmp/log"
    # Eigenes kleines Vorschaufenster unten rechts, spiegelverkehrt
    text=$("$(dirname -- "$(realpath -- "$0")")/qr-kamera.py" "$GERAET" 2>"$log" 9>&-)
    status=$?
    exec 9>&-

    # Kein gültiges UTF-8: dann ist es fast immer Latin-1/Windows-1252
    if ! iconv -f UTF-8 -t UTF-8 <<<"$text" >/dev/null 2>&1; then
        text=$(iconv -c -f WINDOWS-1252 -t UTF-8 <<<"$text")
    fi

    if [[ -z $text ]]; then
        # Fenster geschlossen = Abbruch; echte Fehler anzeigen
        if (( status != 0 )) && grep -q '^ERROR' "$log"; then
            fehler "Kamera konnte nicht gelesen werden:"$'\n\n'"$(head -c 600 "$log")"
        fi
        exit 0
    fi
}

if (( $# )); then
    datei_scannen "$1"
else
    kamera_scannen
fi

kopieren() {
    printf '%s' "$text" | xclip -selection clipboard >/dev/null 2>&1
    notify-send -i edit-copy "$TITEL" "${1:-Text kopiert.}"
}

# GiroCode (Überweisung): Felder zeilenweise nach EPC069-12
girocode() {
    local anzeige_betrag z bic name iban betrag ref zweck info wahl status anzeige i
    local felder=()
    mapfile -t z <<<"${text//$'\r'/}"
    [[ ${z[0]} == BCD && ${z[3]} == SCT ]] || return 1
    bic=${z[4]} name=${z[5]} iban=${z[6]//[[:space:]]/} betrag=${z[7]}
    ref=${z[9]} zweck=${z[10]} info=${z[11]}
    [[ $iban ]] || return 1
    # EUR1234.5 -> 1234,50
    if [[ $betrag =~ ^EUR([0-9]+)([.,]([0-9]{1,2}))?$ ]]; then
        betrag="${BASH_REMATCH[1]},$(printf '%-2s' "${BASH_REMATCH[3]}" | tr ' ' 0)"
        anzeige_betrag="$betrag €"
    else
        anzeige_betrag=${betrag:-nicht angegeben}
    fi

    anzeige="Überweisung (GiroCode)"$'\n\n'
    anzeige+="Empfänger: $name"$'\n'
    anzeige+="IBAN: $(sed 's/.\{4\}/& /g; s/ $//' <<<"$iban")"$'\n'
    [[ $bic ]] && anzeige+="BIC: $bic"$'\n'
    anzeige+="Betrag: $anzeige_betrag"
    [[ $ref ]] && anzeige+=$'\n'"Referenz: $ref"
    [[ $zweck ]] && anzeige+=$'\n'"Verwendungszweck: $zweck"
    [[ $info ]] && anzeige+=$'\n'"Hinweis: $info"

    wahl=$(zenity --question --no-markup --title="$TITEL" --width=450 --text="$anzeige" \
        --ok-label="Alle Felder kopieren" --cancel-label="Abbrechen" \
        --extra-button="Nur IBAN kopieren" 2>/dev/null)
    status=$?
    if [[ $wahl == "Nur IBAN kopieren" ]]; then
        text=$iban
        kopieren "IBAN kopiert."
    elif (( status == 0 )); then
        # Felder direkt in den CopyQ-Verlauf schreiben statt nacheinander ins
        # Clipboard: so kann keins verloren gehen. Reihenfolge von unten nach
        # oben; die IBAN liegt zuoberst und zusätzlich im Clipboard.
        for i in "$zweck" "$ref" "$betrag" "$bic" "$name" "$iban"; do
            [[ $i ]] && felder+=("$i")
        done
        text=$iban
        if copyq_hinzufuegen "${felder[@]}"; then
            kopieren "${#felder[@]} Felder in CopyQ, IBAN im Clipboard."
        else
            kopieren "CopyQ läuft nicht: nur die IBAN wurde kopiert."
        fi
    fi
    return 0
}

copyq_hinzufuegen() {
    local f
    for f in "$@"; do
        timeout 5 copyq add -- "$f" >/dev/null 2>&1 || return 1
    done
}

# WLAN-Freigabe: WIFI:T:WPA;S:Name;P:Passwort;H:true;;  (Sonderzeichen mit \ maskiert)
wlan() {
    local rest feld="" c i typ="" ssid="" pass="" versteckt=no art anzeige wahl status
    [[ ${text^^} == WIFI:* ]] || return 1
    rest="${text:5};"
    for (( i = 0; i < ${#rest}; i++ )); do
        c=${rest:i:1}
        if [[ $c == "\\" ]]; then
            i=$((i + 1)); feld+=${rest:i:1}
        elif [[ $c == ";" ]]; then
            case $feld in
                [Tt]:*) typ=${feld:2}; typ=${typ^^} ;;
                [Ss]:*) ssid=${feld:2} ;;
                [Pp]:*) pass=${feld:2} ;;
                [Hh]:[Tt][Rr][Uu][Ee]) versteckt=yes ;;
            esac
            feld=""
        else
            feld+=$c
        fi
    done
    [[ $ssid ]] || return 1
    [[ -z $typ && $pass ]] && typ=WPA
    case $typ in
        WPA|WPA2|WPA3|WPA/WPA2|WPA2/WPA3) art=wpa-psk ;;
        SAE) art=sae ;;
        ""|NOPASS) art="" pass="" ;;
        *) return 1 ;;    # WEP, Firmen-WLAN: nur als Text anzeigen
    esac

    anzeige="WLAN-Zugang"$'\n\n'"Netzwerk: $ssid"$'\n'
    if [[ $art ]]; then
        anzeige+="Passwort: $pass"
    else
        anzeige+="Offenes Netz ohne Passwort"
    fi
    local knopf=()
    [[ $pass ]] && knopf=(--extra-button="Passwort kopieren")
    wahl=$(zenity --question --no-markup --title="$TITEL" --width=450 --text="$anzeige" \
        --ok-label="Verbinden" --cancel-label="Abbrechen" "${knopf[@]}" 2>/dev/null)
    status=$?
    if [[ $wahl == "Passwort kopieren" ]]; then
        text=$pass
        kopieren "WLAN-Passwort kopiert."
    elif (( status == 0 )); then
        wlan_verbinden "$ssid" "$pass" "$art" "$versteckt"
    fi
    return 0
}

wlan_verbinden() {
    local ssid=$1 pass=$2 art=$3 versteckt=$4 uuid="" neu="" u t meldung sicherheit=()
    notify-send -i network-wireless "$TITEL" "Verbinde mit $ssid …"
    nmcli radio wifi on >/dev/null 2>&1
    nmcli -w 15 device wifi list --rescan yes >/dev/null 2>&1

    # Gibt es schon ein Profil mit gleichem Namen und Passwort? Dann das nehmen.
    while IFS=: read -r u t; do
        [[ $t == 802-11-wireless ]] || continue
        [[ $(nmcli -e no -g 802-11-wireless.ssid connection show "$u" 2>/dev/null) == "$ssid" ]] || continue
        [[ $(nmcli -e no -s -g 802-11-wireless-security.psk connection show "$u" 2>/dev/null) == "$pass" ]] || continue
        uuid=$u
        break
    done < <(nmcli -t -f UUID,TYPE connection show)

    if [[ -z $uuid ]]; then
        uuid=$(</proc/sys/kernel/random/uuid)
        [[ $art ]] && sicherheit=(wifi-sec.key-mgmt "$art" wifi-sec.psk "$pass")
        meldung=$(nmcli connection add type wifi ifname '*' con-name "$ssid" ssid "$ssid" \
            connection.uuid "$uuid" wifi.hidden "$versteckt" "${sicherheit[@]}" 2>&1) ||
            fehler "WLAN „$ssid“ konnte nicht angelegt werden:"$'\n\n'"$meldung"
        neu=1
    fi

    if meldung=$(nmcli -w 45 connection up uuid "$uuid" 2>&1); then
        notify-send -i network-wireless "$TITEL" "Verbunden mit $ssid."
    else
        # Nur das eben selbst angelegte Profil wieder entfernen
        [[ $neu ]] && nmcli connection delete uuid "$uuid" >/dev/null 2>&1
        fehler "Verbindung mit „$ssid“ hat nicht geklappt (außer Reichweite oder falsches Passwort?):"$'\n\n'"$meldung"
    fi
}

girocode && exit 0
wlan && exit 0

anzeige=${text:0:1500}

shopt -s nocasematch
link=
if [[ $text =~ ^(https?://|mailto:)[^[:space:]]+$ ]]; then
    link=$text
elif [[ $text =~ ^www\.[^[:space:]]+$ ]]; then
    link="https://$text"
fi

if [[ $link ]]; then
    wahl=$(zenity --question --no-markup --title="$TITEL" --width=450 --text="$anzeige" \
        --ok-label="Öffnen" --cancel-label="Abbrechen" --extra-button="Kopieren" 2>/dev/null)
    status=$?
    if [[ $wahl == Kopieren ]]; then
        kopieren
    elif (( status == 0 )); then
        xdg-open "$link" >/dev/null 2>&1
    fi
else
    zenity --question --no-markup --title="$TITEL" --width=450 --text="$anzeige" \
        --ok-label="Kopieren" --cancel-label="Abbrechen" 2>/dev/null && kopieren
fi
