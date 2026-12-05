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

## Phase 0 measurements (2026-12-05; Pi 3 at 1280x800, Pi 4 and Pi 5 at 1920x1080, Qt 6.8.2 PySide6, QtMultimedia FFmpeg backend 7.1.5 rpt)
Method: `QMediaPlayer` + `VideoOutput` fullscreen on labwc (Wayland), 12 s, frames counted at the video sink, CPU = all processes (`/proc/stat`, cores), manager stopped during the run. The CEF column is the earlier `tools/decode-bench` result (cores net of idle, software decode): same clips, different counting method, so differences of a few tenths of a core are not significant. Packages were installed temporarily (Pi 4, Pi 5: `dpkg -i`, then removed; Pi 3: unpacked in `/run`, nothing written to the SD) and every board was restored.

### Video: Qt against CEF
| Clip | Pi 3 CEF | Pi 3 Qt | Pi 4 CEF | Pi 4 Qt | Pi 5 CEF | Pi 5 Qt |
|---|---|---|---|---|---|---|
| H.264 720p30 | 28.7 fps, 14/357 dropped, 3.4 cores | 30.3 fps, 0.24 cores | 0.87 cores | 30.3 fps, 0.36 | 0.40 | 30.1 fps, 0.26 |
| H.264 1080p30 | 11.4 fps, 133/266 dropped | 30.8 fps, 0.24 | 1.53 | 30.3 fps, 0.70 | 0.67 | 30.1 fps, 0.51 |
| H.264 1080p60 | - | 58.4 fps, 0.67 | 44.3 fps, 35/600 dropped, 3.5 | 60.6 fps, 0.81 | 59 fps, 1.48 | 60.2 fps, 0.89 |
| H.264 2160p30 | - | not run | - | 21.7 fps, 3.84 (software) | 2.37 | 30.3 fps, 1.81 |
| HEVC 1080p30 | does not play | 28.9 fps, 3.65 (software) | does not play | 30.4 fps, 0.39 | does not play | 30.1 fps, 0.19 |
| VP9 1080p30 | 138/277 dropped | 30.3 fps, 2.36 | 1.82 | 30.2 fps, 1.02 | 0.75 | 30.1 fps, 0.46 |
| AV1 1080p30 | - | 25.8 fps, 2.55 | 2.02 | 30.3 fps, 1.45 | 0.76 | 30.1 fps, 0.59 |
- Qt's FFmpeg backend picks the V4L2 decoder by itself (`h264_v4l2m2m` on Pi 3 and Pi 4, log `driver 'bcm2835-codec'`); HEVC on the Pi 4 and Pi 5 costs 0.39 and 0.19 cores (hardware); Pi 3 HEVC and VP9/AV1 on Pi 3 decode in software. A Pi 4 cannot decode 2160p in hardware.
- Frames seen on screen: Pi 4 (HEVC) by `grabToImage`, Pi 4 and Pi 5 (H.264) by compositor screenshots (`grim`). Pi 3: see "Open problem".

### FFmpeg decode speed (CLI `ffmpeg -benchmark`, 300 frames, output discarded; x real time)
| Clip | Pi 3 sw / v4l2m2m | Pi 4 sw / v4l2m2m | Pi 5 sw |
|---|---|---|---|
| H.264 720p30 | 2.12 / 4.04 | 7.07 / 6.05 | 15.2 |
| H.264 1080p30 | 1.15 / 1.96 | 3.31 / 3.03 | 7.22 |
| H.264 1080p60 | 0.60 / 0.99 | 1.73 / 1.52 | 3.95 |
| H.264 2160p30 | 0.30 / refused | 0.86 / refused | 2.01 |
| HEVC 1080p30 | 1.01 sw (V4L2 stateless: no device) | 2.41 sw / 5.29 `-hwaccel drm` | 5.15 sw / 9.41 `-hwaccel drm` |
| VP9 1080p30 | 1.56 | 3.45 | 7.06 |
| AV1 1080p30 | 0.88 | 2.06 | 4.87 |
- `h264_v4l2m2m` through the CLI is not faster than multi-threaded software on a Pi 4 (it frees the CPU, which is what the Qt measurement shows). `hevc_v4l2m2m` and `-hwaccel v4l2request` do not open on any board; `-hwaccel drm` decodes HEVC on a Pi 4 and Pi 5. A Pi 5 has no H.264 hardware decoder.

### Qt Quick graphics (animated rotated gradient, scaling text with blur-in `MultiEffect`, crawling text; 10 s)
| Board | Backend | Frame rate | CPU |
|---|---|---|---|
| Pi 3 | OpenGL (VC4, GL 2.1) | 60 fps | 0.24 core, 0.26 with the blur |
| Pi 3 | `QT_QUICK_BACKEND=software` | 27 fps | 1.2 cores |
| Pi 4 | OpenGL | 60 fps | 0.14 core |
| Pi 5 | OpenGL | 60 fps | 0.02 core |
- For comparison the CEF canvas test on a Pi 3 ran 16 fps at 182 % of one core. Qt Quick draws rectangles, a gradient and text correctly on the three boards (compositor screenshots, Pi 3 and Pi 5; Pi 4 by item capture).

### Web page in the same Qt scene: QtWebEngine
- `WebEngineView` and a `VideoOutput` share one fullscreen window (video left, an animated test page right). Chromium 122.0.6261.171; `canPlayType`: H.264 and VP9 `probably`, HEVC empty. Compositor screenshots confirm both halves on a Pi 4 and a Pi 5.
- Pi 4: page 33.5 fps, scene 48 fps, 1.92 cores in total (video decoded in hardware beside it). Pi 5: page 60 fps, scene 60 fps, 0.97 cores. Pi 3 not tested (the packages need about 170 MB installed and 300 MB written; no room in `/run`).
- Install cost measured on the Pi 4: 297 MB written to the SD, `libqt6webenginecore6` 48 MB download and 170 MB installed, 76 MB of packages in total.
- Other candidates (CEF through XWayland `SetAsChild`, CEF off-screen into a texture, a CEF toplevel placed by labwc) were not measured: QtWebEngine already satisfies "one scene", so they are the fallback if its Chromium age is a problem.

### PDF
- `libqt6pdf6` (Debian) depends on `libqt6webenginecore6`: QtPdf costs the 170 MB of WebEngine and is out unless WebEngine is chosen anyway. MuPDF is AGPL. `libpoppler-qt6` has no PySide6 binding: it needs a small compiled bridge, a call of `pdftoppm`, or a Poppler binding.
- `pdftoppm` (Poppler 25.03) first page of a 2-page A4 text and vector PDF, including process start, average of 3: 1920x1080: Pi 3 3.1 s, Pi 4 1.2 s, Pi 5 0.73 s; 1280x800: 2.0 s, 0.81 s, 0.48 s. A full-page photographic PDF at 1920x1080: Pi 4 4.6 s, Pi 5 2.5 s (Pi 3 not measured). The next page can be rendered while the current one is shown.

### Open problem: Qt Quick video on the Pi 3
- `VideoOutput` stays black on the Pi 3 (Mesa VC4, GL 2.1) while decoding runs and the frame is correct: same result with the V4L2 decoder and with software decode (`QT_FFMPEG_DECODING_HW_DEVICE_TYPES=none`), with the software Qt Quick backend and with `QT_OPENGL=es2`. Item capture shows a dark green frame (a YUV texture of zeros), the compositor screenshot black. Rectangles, gradients and text on the same window are correct.
- Converting each frame on the CPU (`QVideoFrame.toImage`) costs 197 ms per 720p frame on the Pi 3: not usable.
- Candidates to try: a texture upload written for GL 2.1 (own `QQuickItem`/`QSGTexture` from the V4L2 planes), libmpv's render API, the decoder's DMABUF on a KMS plane. Not tried.
