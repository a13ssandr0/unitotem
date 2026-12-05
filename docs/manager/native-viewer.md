# Native viewer migration

Plan: render every content type except web pages with Qt (video, image, PDF, ticker, boot animation, Welcome and No Assets, split panes) and keep CEF only for web pages; the CEF viewer stays selectable per node until the final comparison passes. Fidelity criterion: perceptual (SSIM) against the CEF stack in two identical VMs. Current viewer: [viewer.md](viewer.md). Open items: `TODO.md`.

Paths: relative to `unitotem-manager/`

## Phase 0: package census (Debian trixie, measured 2026-12-05 from apt metadata on a Pi 4)
| Package | Version | Download / installed |
|---|---|---|
| `libqt6multimedia6` | 6.8.2-8 | 0.5 / 2.0 MB; depends on `libavcodec61`, `libavformat61`, `libavutil59`, `libpulse0`, `libpipewire-0.3-0t64`: FFmpeg backend, no GStreamer |
| `qml6-module-qtmultimedia`, `python3-pyside6.qtmultimedia` | 6.8.2 | 0.1 / 0.6 MB, 0.2 / 1.0 MB |
| `python3-pyside6.qtquick`, `qtqml`, `qml6-module-qtquick`, `-window`, `-controls` | 6.8.2 | each under 0.3 MB download, 0.1-1.8 MB installed |
| `libqt6pdf6`, `python3-pyside6.qtpdf` | 6.8.2+dfsg-4 | 2.0 / 5.1 MB, 0.1 / 0.4 MB (standalone, no QtWebEngine needed) |
| `libqt6webenginecore6` (+ quick, QML module, `python3-pyside6.qtwebenginecore`) | 6.8.2+dfsg-4 | 48.0 / 170.4 MB |
| `libmpv2` | 0.40.0-3 | 0.9 / 2.9 MB |
| `libpoppler-qt6-3t64` | 25.03.0-5 | 0.2 / 0.7 MB |
| `libmupdf-dev` | 1.25.1 | AGPL: excluded |
| `yt-dlp` | 2025.04.30-1 | 2.0 / 10.6 MB (Debian version is old) |
| `libpdfium`, `libva-v4l2-request1` | not in the archive | - |
- The image ships `libqt6quick6` and the FFmpeg libraries (Raspberry Pi build on arm64); it ships no QtMultimedia, QtPdf, QML module or `python3-pyside6.qtquick`.
- QtWebEngine for Qt 6.8 follows Chromium 122 (CEF in use: 147) and adds about 170 MB installed; decided by the web-page spike.
