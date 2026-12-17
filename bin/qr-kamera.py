#!/usr/bin/python3 -I
"""Kleines Kamerafenster unten rechts, spiegelverkehrt, für qr-scan.sh.

Gibt den ersten erkannten QR-Code auf stdout aus. Esc, q oder Schließen bricht
ab (keine Ausgabe). Kamerafehler: Zeile mit "ERROR" auf stderr, Exitcode 2.
Aufruf: qr-kamera.py [/dev/video0]   Breite der Vorschau: QR_BREITE (480)
Zum Testen kann QR_QUELLE eine andere GStreamer-Quelle angeben.
"""
import ctypes as C, os, sys, threading
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Gst", "1.0")
from gi.repository import Gdk, GLib, Gst, Gtk
from PIL import Image, ImageChops, ImageFilter, ImageOps

W, H = 1280, 720
PW = int(os.environ.get("QR_BREITE", "480"))
PH = PW * H // W
RAND, LEISTE = 16, 60      # Abstand zum Rand, Platz für die Mint-Leiste

P, I, U, L = C.c_void_p, C.c_int, C.c_uint, C.c_ulong
z = C.CDLL("libzbar.so.0")
def f(name, res, *args):
    fn = getattr(z, "zbar_" + name); fn.restype = res; fn.argtypes = args; return fn
config = f("image_scanner_set_config", I, P, I, I, I)
scanner = f("image_scanner_create", P)()
config(scanner, 0, 0, 0)    # alle Codearten aus
config(scanner, 64, 0, 1)   # QR-Code an
config(scanner, 64, 4, 1)   # binary: Rohbytes, Zeichensatz nicht raten
create, destroy = f("image_create", P), f("image_destroy", None, P)
fmt, size = f("image_set_format", None, P, L), f("image_set_size", None, P, U, U)
data, scan = f("image_set_data", None, P, P, L, P), f("scan_image", I, P, P)
first = f("image_first_symbol", P, P)
sdata, slen = f("symbol_get_data", P, P), f("symbol_get_data_length", U, P)

def lesen(im):
    raw = im.tobytes()
    img = create()
    fmt(img, int.from_bytes(b"Y800", "little"))
    size(img, *im.size)
    data(img, C.cast(C.c_char_p(raw), P), len(raw), None)
    scan(scanner, img)
    sym = first(img)
    b = C.string_at(sdata(sym), slen(sym)) if sym else b""
    destroy(img)
    return b

# Ausgewertet wird nur das grüne Quadrat plus etwas Rand (QR-Codes brauchen
# ringsum eine freie Zone). Die Laptop-Kamera hat Fixfokus, nahe Codes sind
# unscharf: ohne Nachschärfen liest zbar sie fast nie, damit fast immer.
QUADRAT = 0.6                         # Anteil der Bildhöhe
K = int(H * QUADRAT * 1.3)
FELD = ((W - K) // 2, (H - K) // 2, (W - K) // 2 + K, (H - K) // 2 + K)

def scharf(im, r, p):
    return im.filter(ImageFilter.UnsharpMask(r, p, 0))

def ausgleich(im, r):
    """Ungleichmäßige Beleuchtung entfernen und auf Schwarz/Weiß bringen."""
    d = ImageChops.subtract(im, im.filter(ImageFilter.BoxBlur(r)), 1, 128)
    return d.point(lambda v: 255 if v >= 125 else 0)

def varianten(im):
    """Bearbeitete Fassungen, die ergiebigsten zuerst."""
    yield ausgleich(scharf(im.resize((K // 2, K // 2), Image.BICUBIC), 3, 300), 20)
    glatt = im.filter(ImageFilter.GaussianBlur(1.5))
    s6 = scharf(glatt, 6, 300)
    yield ausgleich(s6, 40)
    yield s6
    yield scharf(glatt, 4, 200)
    yield im

ergebnis = letztes = None
ende = threading.Event()

def suchen(sink):
    global ergebnis, letztes
    while not ende.is_set():
        sample = sink.emit("try-pull-sample", Gst.SECOND // 5)
        if sample is None:
            continue
        buf = sample.get_buffer()
        im = Image.frombytes("L", (W, H), buf.extract_dup(0, W * H))
        letztes = im = im.crop(FELD)
        b = b""
        for v in varianten(im):
            b = lesen(v)
            if b or ende.is_set():
                break
        if b:
            ergebnis = b
            ende.set()
            GLib.idle_add(gefunden)

def gefunden():
    win.get_display().beep()
    Gtk.main_quit()

def abbruch(*_):
    Gtk.main_quit()
    return True

def taste(_w, e):
    if e.keyval in (Gdk.KEY_Escape, Gdk.KEY_q):
        abbruch()

def rahmen(w, cr):
    """Zielrahmen: nur was hier drin ist, wird gelesen. Außen abdunkeln."""
    a = w.get_allocation()
    s = a.height * QUADRAT
    x, y, e = (a.width - s) / 2, (a.height - s) / 2, s * 0.2
    cr.set_source_rgba(0, 0, 0, .55)
    cr.set_fill_rule(1)     # EVEN_ODD: Quadrat aussparen
    cr.rectangle(0, 0, a.width, a.height); cr.rectangle(x, y, s, s)
    cr.fill()
    for farbe, breite in (((0, 0, 0, .6), 5), ((.3, 1, .4, 1), 2.5)):
        cr.set_source_rgba(*farbe)
        cr.set_line_width(breite)
        for px, py, dx, dy in ((x, y, 1, 1), (x + s, y, -1, 1), (x, y + s, 1, -1), (x + s, y + s, -1, -1)):
            cr.move_to(px + dx * e, py); cr.line_to(px, py); cr.line_to(px, py + dy * e)
        cr.stroke()

Gst.init(None)
geraet = sys.argv[1] if len(sys.argv) > 1 else "/dev/video0"
quelle = os.environ.get("QR_QUELLE") or "v4l2src name=kamera"
pipe = Gst.parse_launch(
    f"{quelle} ! video/x-raw,width={W},height={H} ! tee name=t "
    f"t. ! queue leaky=downstream max-size-buffers=1 ! videoscale ! video/x-raw,width={PW},height={PH} "
    "! videoconvert ! videoflip method=horizontal-flip ! videoconvert ! gtksink name=bild sync=false "
    "t. ! queue leaky=downstream max-size-buffers=1 ! videoconvert ! video/x-raw,format=GRAY8 "
    "! appsink name=scan max-buffers=1 drop=true sync=false")
if pipe.get_by_name("kamera"):
    pipe.get_by_name("kamera").set_property("device", geraet)

win = Gtk.Window(title="QR-Code vor die Kamera halten")
win.set_default_size(PW, PH)
win.set_resizable(False)
win.set_keep_above(True)
win.set_icon_name("camera-web")
over = Gtk.Overlay()
bild = pipe.get_by_name("bild").get_property("widget")
bild.set_size_request(PW, PH)
over.add(bild)
ziel = Gtk.DrawingArea()
ziel.connect("draw", rahmen)
over.add_overlay(ziel)
over.set_overlay_pass_through(ziel, True)
win.add(over)
win.connect("delete-event", abbruch)
win.connect("key-press-event", taste)
g = (win.get_display().get_primary_monitor() or win.get_display().get_monitor(0)).get_geometry()
win.set_gravity(Gdk.Gravity.SOUTH_EAST)
win.move(g.x + g.width - PW - RAND, g.y + g.height - PH - LEISTE - RAND)
win.show_all()

fehler = None
def meldung(_bus, m):
    global fehler
    if m.type == Gst.MessageType.ERROR and not fehler:
        fehler = m.parse_error()[0].message
        Gtk.main_quit()
bus = pipe.get_bus()
bus.add_signal_watch()
bus.connect("message", meldung)

pipe.set_state(Gst.State.PLAYING)
faden = threading.Thread(target=suchen, args=(pipe.get_by_name("scan"),), daemon=True)
faden.start()
Gtk.main()
ende.set()
faden.join(2)
win.hide()
pipe.set_state(Gst.State.NULL)
if ergebnis:
    sys.stdout.buffer.write(ergebnis.replace(b"\0", b""))
elif letztes and os.environ.get("XDG_RUNTIME_DIR"):
    # Abgebrochen ohne Treffer: letztes Bild zur Fehlersuche (nur im RAM)
    letztes.save(os.path.join(os.environ["XDG_RUNTIME_DIR"], "qr-kamera-letztes.png"))
if fehler and not ergebnis:
    print("ERROR:", fehler, file=sys.stderr)
    sys.exit(2)
