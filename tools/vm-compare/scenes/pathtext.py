import os, sys, importlib.util
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
from PySide6.QtGui import QGuiApplication, QImage, QPainter, QPainterPath, QFont, QFontDatabase, QColor, QTransform
from PySide6.QtCore import Qt, QPointF
spec = importlib.util.spec_from_file_location("ssim", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vmcompare-ssim.py")); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
app = QGuiApplication(sys.argv)
fid = QFontDatabase.addApplicationFont("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"); fam = QFontDatabase.applicationFontFamilies(fid)[0]
W, H = 1920, 1080; vw = W / 100
img = QImage(W, H, QImage.Format_RGB32); img.fill(QColor("black"))
p = QPainter(img); p.setRenderHint(QPainter.Antialiasing, True); p.setPen(Qt.NoPen); p.setBrush(QColor("white"))
BASE = 100  # outline built at a large integer size, scaled to the fractional target (vector scaling, no hinting)
def text(s, size, x, baseline, centered=False):
    f = QFont(fam); f.setPixelSize(BASE); f.setHintingPreference(QFont.PreferNoHinting)
    path = QPainterPath(); path.addText(0, 0, f, s)
    k = size / BASE; w = path.boundingRect().right() * k
    from PySide6.QtGui import QFontMetricsF
    adv = QFontMetricsF(f).horizontalAdvance(s) * k
    if centered: x = (W - adv) / 2
    t = QTransform(); t.translate(x, baseline); t.scale(k, k); p.drawPath(t.map(path))
asc, desc = 1901 / 2048, 483 / 2048
def base_for(top, lh, fs): return top + (lh - (asc + desc) * fs) / 2 + asc * fs
fs = 3.5 * vw; lh = 1.2 * fs; top = H / 2 - (lh + 8) / 2
SNAP = len(sys.argv) > 2 and sys.argv[2] == "snap"
b1 = base_for(top, lh, fs); b1 = round(b1) if SNAP else b1
text("No Assets", fs, 0, b1, centered=True)
fs = vw; lh = 1.5 * fs; top = H - vw - 4 * lh
for i, s in enumerate(["UniTotem 2026.12~dev2", "Running on Debian GNU/Linux 13 (trixie)", "IP address: 10.0.2.15", "Hostname: unitotem-77818e"]):
    b = base_for(top + i * lh, lh, fs); b = round(b) if SNAP else b
    text(s, fs, vw, b)
p.end(); img.save(sys.argv[1])
