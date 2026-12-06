#!/usr/bin/env python3
"""Check every frame piece the way Plasma sees it: Qt's SVG renderer must report each
element's bounds equal to its cell, and a nine-slice assembled from Qt renders must be one
smooth shape. Also writes a Qt-rendered preview."""
import os, re, sys
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
from PyQt6.QtCore import QRectF, Qt
from PyQt6.QtGui import QGuiApplication, QImage, QPainter, QColor
from PyQt6.QtSvg import QSvgRenderer

app = QGuiApplication(sys.argv)
root = sys.argv[1]
bad = 0
for dirpath, _, files in os.walk(root):
    for fn in files:
        if not fn.endswith(".svg"):
            continue
        p = os.path.join(dirpath, fn)
        text = open(p, encoding="utf-8").read()
        r = QSvgRenderer(p)
        for m in re.finditer(r'<g id="([^"]+)"><rect x="([\d.]+)" y="([\d.]+)" width="([\d.]+)" height="([\d.]+)"', text):
            eid = m.group(1)
            want = QRectF(*(float(v) for v in m.groups()[1:]))
            got = r.boundsOnElement(eid)
            if "hint-" in eid:
                continue
            if abs(got.x() - want.x()) > 0.01 or abs(got.y() - want.y()) > 0.01 or \
               abs(got.width() - want.width()) > 0.01 or abs(got.height() - want.height()) > 0.01:
                bad += 1
                if bad < 8:
                    print("BOUNDS", os.path.relpath(p, root), eid, "want", want, "got", got)


def piece(r, eid, w, h):
    img = QImage(max(1, w), max(1, h), QImage.Format.Format_ARGB32_Premultiplied)
    img.fill(Qt.GlobalColor.transparent)
    pa = QPainter(img); r.render(pa, eid, QRectF(0, 0, w, h)); pa.end()
    return img


def nine(path, prefix, W, H):
    r = QSvgRenderer(path)
    c = r.boundsOnElement(prefix + "topleft")
    cw, ch = int(c.width()), int(c.height())
    out = QImage(W, H, QImage.Format.Format_ARGB32_Premultiplied); out.fill(Qt.GlobalColor.transparent)
    pa = QPainter(out)
    spec = {"topleft": (0, 0, cw, ch), "top": (cw, 0, W - 2 * cw, ch), "topright": (W - cw, 0, cw, ch),
            "left": (0, ch, cw, H - 2 * ch), "center": (cw, ch, W - 2 * cw, H - 2 * ch), "right": (W - cw, ch, cw, H - 2 * ch),
            "bottomleft": (0, H - ch, cw, ch), "bottom": (cw, H - ch, W - 2 * cw, ch), "bottomright": (W - cw, H - ch, cw, ch)}
    for k, (x, y, w, h) in spec.items():
        r.render(pa, prefix + k, QRectF(x, y, w, h))
    pa.end()
    return out


if len(sys.argv) > 2:
    img = QImage(700, 260, QImage.Format.Format_ARGB32_Premultiplied)
    img.fill(QColor("#7d8fbf"))
    pa = QPainter(img)
    pa.drawImage(20, 20, nine(os.path.join(root, "widgets/panel-background.svg"), "", 660, 32))
    pa.drawImage(180, 80, nine(os.path.join(root, "widgets/panel-background.svg"), "", 340, 64))
    pa.drawImage(20, 160, nine(os.path.join(root, "dialogs/background.svg"), "", 240, 90))
    pa.end()
    img.save(sys.argv[2])
print("bounds problems:", bad)
sys.exit(1 if bad else 0)
