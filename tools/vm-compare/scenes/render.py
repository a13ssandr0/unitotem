#!/usr/bin/env python3
"""Renders a QML scene offscreen (Qt Quick software backend) and saves it as PNG. usage: render.py scene.qml out.png [W H] [prop=value ...]"""
import os, sys
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen"); os.environ.setdefault("QT_QUICK_BACKEND", "software"); os.environ.setdefault("QT_FONT_DPI", "96")
from PySide6.QtCore import QUrl, QTimer
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
scene, out = sys.argv[1], sys.argv[2]
w, h = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 and sys.argv[3].isdigit() else (1920, 1080)
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setResizeMode(QQuickView.SizeRootObjectToView); v.resize(w, h); v.setSource(QUrl.fromLocalFile(os.path.abspath(scene)))
root = v.rootObject()
for kv in sys.argv[3:]:
    if "=" in kv: k, val = kv.split("=", 1); root.setProperty(k, {"true": True, "false": False}.get(val, val))
v.show()
def grab():
    v.grabWindow().save(out); app.quit()
QTimer.singleShot(800, grab); app.exec()
