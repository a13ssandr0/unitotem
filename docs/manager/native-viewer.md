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

### Video on the Pi 3: cause, tests and options (2026-12-06)
- Cause: the VC4 driver (Mesa 26.2, GL 2.1 and ES 2.0) lists neither `GL_ARB_texture_rg` nor `GL_EXT_texture_rg`, so one-channel (R8) and two-channel (RG8) textures do not exist. QtMultimedia uploads planar YUV frames as R8 planes (NV12 as R8 + RG8). The planes read as zeros: a flat dark green (desktop GL) or black (ES 2.0 context forced with `QSurfaceFormat.setRenderableType(OpenGLES)`; `Qt.AA_UseOpenGLES` and `QT_OPENGL=es2` alone changed nothing). Known Qt bug QTBUG-114104 "R8 is not supported on GLES 2.0 only systems"; forum workaround (not Qt's): in `qvideotexturehelper.cpp` use `RED_OR_ALPHA8` instead of `R8`, make the triplanar YUV shader read `.a`, and mark NV12 invalid so YUV420P is chosen. Debian's `libqt6multimedia6` 6.8.2-8 still fails, so a Qt that lists the bug as fixed in 6.8.2 does not cover this driver (the ticket text could not be read; unverified).
- Tests (Pi 3, 4 s clips, compositor screenshots): YUV420P (software and V4L2), NV12, YUV444, MJPEG: flat green, identical across 8 s; an RGB clip (`qtrle`, ARGB): correct picture in both GL and ES contexts, 0.63-0.66 cores. The decoder works (0.2-0.3 cores); `QVideoFrame.toImage` returns the right frame but costs 197 ms per 720p frame.
- mpv 0.40.0 (Debian, 24 packages, 5 MB, unpacked in `/run`) with `--hwdec=v4l2m2m-copy --vo=gpu` on the Pi 3: the picture is correct (compositor screenshot), "Using hardware decoding (v4l2m2m-copy)", 720p30: 1 frame dropped, about 0.9 cores; 1080p30: about 1.1 cores, 13 frames dropped over a loop of 14 s (CPU = all processes over 10 s, 4 cores; frame copy of the `-copy` mode). CEF could not play 1080p at all (11 fps). mpv's GL renderer draws YUV on VC4 correctly.
- Zero copy (reference: Kodi played H.264 1080p on a Pi 3 with the same decoder): mpv `--hwdec=v4l2m2m --vo=dmabuf-wayland` (DRM_PRIME frames handed to Wayland as dmabuf buffers, no GL sampling) on the Pi 3 at 1080p30: about 0.12 cores (118 busy jiffies of 3952 over 10 s, 4 cores), no dropped frames reported, picture correct (compositor screenshot). The same hardware decoder with `--vo=gpu` copies frames: about 1.4 cores and 13 dropped frames. So the decoder is not the limit, the way frames reach the screen is.
- Options for the Pi 3, none built yet: (a) rebuild `qt6-multimedia` with the three-line workaround (Qt's decoder path stays: 0.24 cores at 1080p30); (b) libmpv's render API into the Qt scene (`python3-mpv`, one GL context shared with Qt Quick; not tried); (c) keep the CEF viewer on the Pi 3; (d) a zero-copy path of our own: V4L2 DRM_PRIME frames as an EGLImage external texture (`GL_OES_EGL_image_external` is present on VC4) or as a Wayland dmabuf subsurface; QtMultimedia has no DRM_PRIME path (its hardware frames use VA-API, CUDA and similar), so this is new code in Qt Multimedia or in the viewer; `vo=dmabuf-wayland` needs its own Wayland surface and is not available through libmpv's render API (inference, not tried).

## QtWebEngine, Chromium 147 and newer Qt (research 2026-12-06, https://wiki.qt.io/QtWebEngine/ChromiumVersions)
| Qt | Chromium base | Security base (latest point release) |
|---|---|---|
| 6.8.2 (Debian trixie) | 122.0.6261.171 | 132 |
| 6.8.7 | 130 | 146 |
| 6.8.8 (LTS) | 134.0.6998.208 | 148 |
| 6.9.3 | 130 | 140 |
| 6.10.3 | 134 | 146 |
| 6.11.3 | 140.0.7339.264 | 155 |
| dev (6.12, unreleased) | 140 | 151 |
- Qt backports security fixes from recent Chrome releases to supported versions. From 6.12 WebEngine has its own version line (first release 6.140.0 on Chromium 140); a newer base is planned for later, no date.
- Chromium 147 inside QtWebEngine is not offered by Qt: the base is the `qtwebengine-chromium` fork plus the `src/core` glue, coupled to the Chromium milestone; going from 140 to 147 ourselves is the rebase work Qt's team does per milestone (effort not found, no community effort found). Inference.
- Build facts: C++20 (GCC 10 or Clang 17), CMake 3.19, Node 20, Python 3.8, Ninja, gperf, bison, flex; cross build for a Pi with trixie: https://wiki.qt.io/RaspberryPiWithQt6WebEngine (host `gn`, arm64 sysroot, toolchain file; needs about 16 GB of image space with debug info). A Qt 6.8.1 arm64 build on a 64 GB VM was killed (a compile step above 100 GB, QTBUG-133045): the 128-core, 256 GB server is adequate; emulated arm64 is not. `-webengine-proprietary-codecs` gives H.264 and MP3.
- V4L2: nothing in Qt's documentation; its VideoAcceleration page names VA-API and GBM and lists the Pi only as a future item; our V4L2 tweaks of the CEF build would have to be ported. The kernel gained `NV12MT_COL128` and `NV12MT_10_COL128` for `rpi-hevc-dec` (LKML, March 2026, v6); no Chromium change for them was found.
- Debian: trixie 6.8.2+dfsg-4; sid and forky 6.10.2+dfsg-3 (Chromium 134 base); trixie-backports not checked.
- Reading: the Debian 6.8.2 package is 25 milestones behind CEF 147; the best Qt bases (134 in 6.8.8, 140 in 6.11) are still older than 147. For web pages CEF 147 stays the current choice unless the user accepts an older base with backported security fixes.

## yt-dlp (research 2026-12-06; verified = read in a source, inference otherwise; not legal advice)
- Licence: Unlicense (from memory, not fetched); fine inside a GPL-3.0 distribution as separate software (inference). Debian trixie has 2025.04.30-1 (stale); trixie-backports 2026.11.23-1~bpo13+1; testing 2026.11.23-1 (https://tracker.debian.org/pkg/yt-dlp). YouTube needs a JavaScript runtime (Deno 2.3+, Node 22+, QuickJS, Bun deprecated) plus the yt-dlp-ejs solver (https://github.com/yt-dlp/yt-dlp/wiki/EJS); their licences were not verified.
- Operation: YouTube enforces PO tokens for several clients and answers 403 without them (https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide); extraction breaks every few weeks (inference), so an immutable image needs the tool in DATA with an updater; `-g` URLs are short-lived and IP-bound (resolve right before playback); a selector such as `-f "bv*[vcodec^=avc1][height<=1080]+ba/b[vcodec^=avc1]"` favours H.264 for the Pi decoders.
- Terms and law: YouTube's terms forbid automated access, downloading and circumvention and name the embedded player as the allowed way (https://www.youtube.com/t/terms); the 2020 DMCA takedown of youtube-dl was reversed by GitHub, no merits ruling (https://www.eff.org/deeplinks/2020/11/github-reinstates-youtube-dl-after-riaas-abuse-dmca); Hamburg courts held a host liable for hosting youtube-dl (2023, appeal dismissed, German law, distribution not use; https://torrentfreak.com/court-rejects-appeal-of-youtube-dl-hosting-provider-uberspace-241127-1/). No EU case on use or on yt-dlp distribution found (not exhaustive). Needs a lawyer: showing third-party video on a public screen (communication to the public, collecting societies), embed versus extraction, liability of shipping an off-by-default tool.
- Recommendation for the product: ship embeds (iframe in the web-page component), direct file URLs, HLS and RTSP; do not ship yt-dlp, a JavaScript runtime or the solver in the image; if offered at all, an operator-installed add-on in DATA, off by default, not advertised for YouTube, limited to sites that allow downloading. Settings warning: "Extracting streams may violate the site's terms and copyright law; use only content you own or are licensed to show."

## PDF page cache (design)
- Pages are rendered once at the output resolution (and fit mode) and kept as images; the viewer shows an image, never the PDF engine. Key: file content hash, page, output width and height, rotation, fit, background colour.
- The next pages of the playlist are rendered ahead in a worker (`pdftoppm`-class renderer: 0.7-1.2 s per page on a Pi 5 and Pi 4, 3 s on a Pi 3, a photographic page 2.5-4.6 s), so the displayed page never waits.
- A change of output resolution, rotation or fit invalidates the set: the new renders are created first, the old ones are deleted only after the new ones exist (the old pages stay on screen meanwhile).
- Storage and size limits are open: tmpfs (lost at reboot, no SD writes) against a bounded cache on DATA (survives reboots; SD wear).

## Decisions (user, 2026-12-06)
- Pi 3 video: a zero-copy path of our own (V4L2 DRM_PRIME frames as an EGLImage external texture or a Wayland dmabuf subsurface), as Kodi did; QtMultimedia has none, so it is new code. The Qt 6.12 result below shows a simpler route that already displays; zero copy stays the goal for CPU cost.
- Web pages: QtWebEngine on the Chromium 140 base (Qt 6.11 and 6.12 / WebEngine 6.140), "better than nothing"; CEF 147 stays as the selectable fallback.
- PDF cache: on disk, no size limit, but pages are stored compressed (never PPM) so the cache does not grow to many times the PDF. Measured 2026-12-06 at 1920x1080 against the PDF size: a text and vector page of a 34 KiB PDF: PPM 6075 KiB (179x), PNG 550 KiB, JPEG q90 637 KiB, lossless WebP 20 KiB (0.6x), lossy WebP q92 364 KiB; its mostly empty page: lossless WebP 2 KiB, PNG 14 KiB; a full-page photographic PDF of 158 KiB: PPM 6075 KiB (38x), PNG 1278 KiB, lossless WebP 964 KiB, JPEG q90 219 KiB (1.4x), lossy WebP q92 184 KiB (1.2x). Rule: store each page as lossless WebP and as lossy WebP q92 and keep the smaller when the lossless one exceeds 3 times the PDF page share; Qt reads WebP through `qtimageformats` (in the build stages).
- yt-dlp: discussed only at the end of the migration; the assessment above is kept.

## Qt 6.12.1 and QtWebEngine 6.140 from the PySide6 wheels (2026-12-06)
Test setup: the official aarch64 wheels `PySide6_Essentials`, `PySide6_Addons` and `PySide6_WebEngine` 6.12.1 (`manylinux_2_39`, Python 3.13), unpacked into an isolated directory on the DATA partition (about 675 MB, 49-556 MB written to the SD per board), `PYTHONPATH` only, system packages untouched, deleted afterwards. The wheels bundle Qt's own FFmpeg 8 (no V4L2) and have no proprietary codecs in the web engine; the system libraries needed beyond the image: `libminizip1t64` only. `QtWebEngineProcess` needs its execute bit after unzipping.
- QtWebEngine 6.140.0 is `Chrome/140.0.0.0`. Video (software decode, 720p) in the left half and a test page in the right half of one window: Pi 4 page 60.2 fps, scene 59.4 fps, 2.29 cores in total (Debian 6.8.2 on Chromium 122: page 33.5 fps with hardware video); Pi 5 page 60 fps, 0.66 cores. `canPlayType`: VP9 yes, H.264 and HEVC empty: the web engine of the wheel was built without proprietary codecs. A web page with an H.264 `<video>` needs our own build with `-webengine-proprietary-codecs`.
- Pi 3 video with Qt 6.12.1: black with the default (desktop GL 2.1) context, correct picture with an OpenGL ES 2.0 context (`QSurfaceFormat.setRenderableType(OpenGLES)` before the application is created): Qt 6.12's `qvideotexturehelper.cpp` falls back from R8 to `RED_OR_ALPHA8` when R8 is unsupported (the code is also in 6.11.3). Decode was software in this test (the wheel's FFmpeg has no V4L2): 720p30, 1.6 cores; with the system FFmpeg (V4L2) the decode cost measured with Qt 6.8 was 0.24 cores.
- Consequence: no Qt patch is needed for the Pi 3 display; the viewer must request an ES context on VC4. Qt Multimedia against the image's FFmpeg (Raspberry Pi build with V4L2) needs our own Qt Multimedia build.
- Qt sources: https://download.qt.io/official_releases/qt/6.11/6.11.3/ (`qtbase`, `qtshadertools`, `qtdeclarative`, `qtsvg`, `qtwayland`, `qtmultimedia`, `qtwebchannel`, `qtpositioning`, `qtwebengine`); the build server has 144 cores and 251 GB of RAM, `/nas/qt-build` (created) holds the sources.

## Phase 1: identical-VM test bed (2026-12-06)
- Two libvirt domains from one disk image (the newest amd64 image, the 2026.12~dev11 manager packages installed on top; both overlays on the same golden layer, so file content, machine id and hostname are identical), 4 vCPU, 4 GiB, virtio GPU at 1920x1080 on both, QEMU user-mode networking so both guests show the same IP on the Welcome and No Assets pages (`10.0.2.15`; host forwards of ssh and https per VM). Scripts, domain XML and a calibration set live in `work/agents/cmpvm/` (git-ignored); files `/var/tmp/unitotem-vm/unitotem-cmp-*` (8.6 GB).
- Capture: `virsh screenshot` (PPM, PNG by PIL); virtio-gpu leaves stale regions after a partial repaint, so a DPMS off and on (`wlopm --off Virtual-1; wlopm --on Virtual-1`) precedes every capture of a static screen.
- Calibration, same stack against same stack, `tools/vm-compare/vmcompare-noise.py`, tolerance 2/255: No Assets, image contain, cover and fill (a 1200x1200 test image) give SSIM 1.000000 and 0.0000 % different pixels (bit-exact). The Welcome page is a continuous colour animation and loads at a different moment in each VM: SSIM 0.9877 to 0.9989 at equal elapsed time, 0.9901 to 0.99998 when each frame of A is matched with the best frame of B. Threshold rule: static scenes must match exactly (anything below 1.0 is a real difference); animated scenes use phase-matched frames and a threshold near 0.98.
- Findings on the way: the viewer applies a changed `fit` only on a new Show (`Scheduler/edit_asset` on the current asset does not repaint it); an upload already creates a disabled asset; `unitotem-viewer` needs `wtype`, which the 2026-11-25 image lacks (newer images carry it); the guest `/var/tmp` is a 64 MiB tmpfs (install with `TMPDIR` on DATA). The libvirt `passt` backend crashes on this host.

## Qt 6.12 build for the image (tools/qt-build)
- Sources: Qt 6.12.1 modules (`qtbase`, `qtshadertools`, `qtdeclarative`, `qtsvg`, `qtimageformats`, `qtwayland`, `qtmultimedia`, `qtwebchannel`, `qtpositioning`), QtWebEngine 6.140.0 (Chromium 140.0.7339.264) and PySide6 6.12.1 from download.qt.io; `fetch-sources.sh` verifies each tarball against the `md5sums.txt` of its directory (PySide publishes none: the sha256 is logged).
- Environment: containers on the build server from Debian trixie (`Dockerfile`, `deps.txt`); arm64 is cross compiled with Debian multiarch (`Dockerfile.arm64`: `crossbuild-essential-arm64`, `:arm64` development packages, FFmpeg development files from the Raspberry Pi archive pinned for `libav*`, host runtime libraries so the amd64 Qt tools run in the same container; the archive key is the packaged `raspberrypi-archive-keyring`, as in `unitotem/stage1-packages.sh`).
- `run.sh ARCH STAGE...` runs `build-qt.sh` detached (stages: base shadertools declarative svg imageformats wayland multimedia webchannel positioning webengine; a finished stage is skipped); `run-pyside.sh amd64`; `run-package.sh ARCH VERSION` makes `unitotem-qt6` (about 117 MB) and `python3-unitotem-pyside6` (about 6.7 MB) under `/usr/lib/unitotem-qt`, next to the distribution Qt; `Depends` come from the `DT_NEEDED` entries mapped to Debian packages.
- Configuration: Wayland only (no X11 plugin), desktop OpenGL with EGL (an OpenGL ES context is requested at run time on VC4), CUPS on (PySide's WebEngineQuick binding needs `Qt::PrintSupport`), FFmpeg from the system for QtMultimedia (VAAPI on), WebEngine with `-webengine-proprietary-codecs`, no WebRTC, spell checker, PDF or extensions.
- Measured on the build server (144 cores, 251 GB): Qt base 3 minutes, all other modules about 10 minutes, QtWebEngine (Chromium, 22096 build steps) about 35 minutes, PySide6 about 15 minutes. Result checked 2026-12-06: the amd64 packages install in a clean `debian:trixie` container with their dependencies and import `QtCore`, `QtQuick`, `QtMultimedia`, `QtWebEngineQuick`: Qt 6.12.1, PySide6 6.12.1, Chromium 140.0.7339.264; installed size 433 MB.
- Cross build pitfalls (QtWebEngine arm64): Qt wipes the cached `PKG_CONFIG_EXECUTABLE` and a second `find_package(PkgConfig)` (from `FindSnappy.cmake`) then reports it missing, so WebEngine refuses to configure: pass `-DQT_BUILD_INTERNALS_SKIP_PKG_CONFIG_ADJUSTMENT=ON -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config`; GN and the other build-time tools need `PKG_CONFIG_LIBDIR` (the arm64 `.pc` directories) exported in the environment, the toolchain file only reaches CMake; Chromium's host toolchain needs host-architecture development packages, and apt then replaces the `:arm64` development files of packages that cannot be co-installed (nspr, nss): the container unpacks the missing `:arm64` pkg-config files and library symlinks by hand; the host Qt tools need the amd64 runtime libraries in the same container.
- Pitfalls met: an orphan container of the same name makes `docker run` fail (the launchers remove it first); `libwayland-bin` and Python development packages cannot be co-installed for :arm64; a failed run leaves its `.failed` sentinel until the next `run.sh` clears it.

## Own Qt 6.12 build on the boards (2026-12-06)
- arm64 packages built on the server (Chromium 140 cross compiled in about 40 minutes, PySide6 cross compiled): `unitotem-qt6` 97 MB (357 MB installed), `python3-unitotem-pyside6` 5.6 MB; amd64: 117 MB (433 MB installed) and 6.7 MB. Tested by installing them temporarily (Pi 4, 698 MB written to the SD, removed afterwards) or by unpacking them on the DATA partition and running with `PYTHONPATH` and `LD_LIBRARY_PATH` (Pi 3, nothing installed); one missing runtime package was needed (`libminizip1t64`), the others are in the image.
- QtWebEngine 6.140.0 (Chromium 140.0.7339.264) with proprietary codecs: `canPlayType` H.264 and VP9 `probably`, HEVC empty. Video (H.264 1080p30, V4L2 decode) in the left half and the test page in the right half of one window, Pi 4: page 24.4-28 fps, scene 40 fps, 2.0 cores in total. The page alone (no video) runs at 59.9 fps with 1.66 cores in total in the same build; the drop to 24-28 fps appears when the 1080p V4L2 video is shown beside it (GPU and memory bandwidth shared on a Pi 4; the wheel test used a 720p software-decoded clip): not a build regression.
- QtMultimedia built against the image's FFmpeg 7.1 (Raspberry Pi build, V4L2 decoders), measured through `QMediaPlayer` and `VideoOutput`:
  - Pi 4: H.264 720p30 30.2 fps 0.35 cores; 1080p30 30.3 fps 0.68; 1080p60 60.7 fps 0.74; 2160p30 20.9 fps 3.89 (software); HEVC 1080p30 30.0 fps 0.35; VP9 1.03; AV1 1.5. Same as the distribution Qt 6.8.
  - Pi 3, OpenGL ES 2.0 context (`QSurfaceFormat.setRenderableType(OpenGLES)` before the application): H.264 720p30 and 1080p30 are displayed correctly (compositor screenshots) at 30.4 fps; CPU in total 1.05 cores (720p) and 1.17 cores (1080p) with the V4L2 decoder and texture upload; with the default desktop-GL context the picture stays black. CEF played 1080p at 11 fps. Zero copy (mpv, 0.12 cores) remains the lower bound.

## Text fidelity: No Assets scene against the CEF stack (2026-12-06)
- Reference: the CEF No Assets page captured in the comparison VM (1920x1080, DejaVu Sans, the only font family of the image). Candidates rendered offscreen (Qt Quick software backend, `QT_FONT_DPI=96`), compared with `tools/vm-compare/vmcompare-ssim.py` (SSIM of luma, tolerance 2/255); scenes and scripts in `tools/vm-compare/scenes/`.
- `Text` items with the CSS geometry (3.5vw heading, 1vw lines, line-height 1.2 and 1.5, baseline from the font metrics): SSIM 0.9888, 0.60 % of the pixels differ; the heading is aligned to the pixel, the four info lines are 1 % narrower. Cause: Qt's FreeType engine rounds the pixel size to an integer (19 px instead of 19.2 px; `QFontMetricsF` gives the same width for 14.4 pt and 19 px), while CEF uses the fractional size of `1vw`.
- Text as vector outlines (`QPainterPath.addText` at a large integer size, scaled to the fractional size, baseline snapped to the pixel as Chromium does): SSIM 0.9945, 0.44 % of the pixels differ, all on glyph edges. A bit-exact match needs the same rasteriser and gamma; 0.994 is the level reached with Qt's rasteriser against Skia. A native viewer that must look the same for `vw`-based sizes draws text through paths (or a custom scene graph item), not through `Text`.
- Threshold proposal for static text scenes: 0.99 (the same-stack noise is 1.000); images and gradients without text should match to 0.999 or better.

## Image integration (agent report, 2026-12-06)
- `unitotem-qt6` (Qt 6.12.1 and WebEngine 6.140 runtime) and `python3-unitotem-pyside6` are built by `tools/qt-build/run-package.sh ARCH VERSION` and copied by `tools/qt-build/publish-debs.sh VERSION [ARCH...]` (env `QT_BUILD_HOST`) into `build/extra-debs/ARCH/`, like `python3-cefpython3`; stage 1 requires both for the target architecture and the lock records them as local packages. `unitotem-viewer` depends on both. They install under `/usr/lib/unitotem-qt`, out of the loader path, next to Debian's PySide6 used by the CEF viewer.
- Trimmed by `package.sh` (it fails if a kept QML module imports a trimmed one or a kept library needs a trimmed Qt library): build tools and `gn`, Quick Controls styles Material, Universal, FluentWinUI3 and Imagine, Labs StyleKit, the Wayland compositor API, qmltooling and qmllint plugins, the GTK3 platform theme, tslib and linuxfb plugins (they alone pulled GTK 3, pango, gdk-pixbuf and tslib into `Depends`), the WebEngine devtools pak and every locale but en-US, PySide6 headers, typesystems, stubs and the generator. Not trimmed: `libQt6WebEngineCore` (172-176 MB), PySide6 QtOpenGL, QtWidgets, QtPrintSupport.
- Size: installed 314 MB amd64 and 302 MB arm64 (untrimmed 443 and 397); debs 90.3 and 79.6 MB. Root used becomes about 2.2 GB on a Pi and 2.9 GB on a PC (computed from the 2026.11.52 table, not from a build); the compressed image and each update grow by about 80-90 MB (inferred from the debs).
- Dependencies beyond the image set: `libminizip1t64` and `libharfbuzz-subset0` on both architectures (both in the Debian archive; the Raspberry Pi archive offers neither).
- `verify-image.sh` has eight own-Qt checks (viewer `Depends`, installed `Depends`, ELF architecture, `QtWebEngineProcess` and its resources, Wayland and EGL plugins, trimmed items absent, loader path untouched, licence files); run against a fake root from the extracted debs: 8 pass, wrong architecture fails.
- Licences: Qt LGPL-3.0 with GPL options; `QtWebEngineProcess` and the Wayland client graphics plugins are GPL-3.0-only (the product is GPL-3+); the debs carry DEP-5 copyright, 392 shipped Chromium components with licence texts, the Qt GPL exception and the SBOMs. Only Qt Multimedia links the system FFmpeg; WebEngine bundles Chromium's FFmpeg (proprietary codecs).
- Dry run: `pkglock.py check` exits 20 (security updates: 10 on amd64, 25 on arm64), so the next build renews both locks, which then include the Qt debs and the two libraries; commit the locks after the build. Functional test of the trimmed amd64 packages in a clean `debian:trixie` container (offscreen): imports, a WebEngine page, the DevTools port answers (`/json/version` QtWebEngine 6.140.0, Chrome 140). Not tested: arm64 on a board with the trimmed packages, GPU rendering, a non-en-US system locale.

## Native components (`native/`, 2026-12-06)
Fidelity is luma SSIM against the CEF stack in the identical VM (1920x1080) unless stated. Tests: `manager/tests/test_native_*.py` (run under the image-like font set, only DejaVu plus the app font).

### Stage, panes, layout, web view (`layout.py`, `panes.py`, `stage.py`, `webengine.py`, `qml/{Stage,Pane,WebView,TouchSetup}.qml`, `qml/Geometry.js`)
- Layout rules ported from `boot-screen.html`: at most 8 panes, depth 4, ratios 0.1-0.9, area at least 5 %, plain margin colour. Both edges of every box are snapped to pixels (no gap, no overlap); `Geometry.js` equals `layout.py` (tested on 400 random cases).
- A pane list model keeps each pane's item alive through splits, closes and splitter drags. A `Show` for a pane that does not exist yet waits (latest only); waiting shows for panes the layout did not create are dropped.
- Web pages are `WebEngineView` items sharing one persistent profile. A page loads out of sight and replaces the old view when loaded, failed or after 10 s; a showing page stays visible while the next one navigates. Dialogs, popups, downloads, fullscreen and permission prompts are refused. Zoom is the browser zoom factor (0.25-5); without pinch a script sets `touch-action: pan-x pan-y`.
- `webengine.prepare_environment()` sets `QTWEBENGINE_CHROMIUM_FLAGS` and `QTWEBENGINE_REMOTE_DEBUGGING=127.0.0.1:9223`; GPU flags exist for `pi`, `pi3` and `software` only.
- Screensaver: home page below, playlist above, a shield swallows the first touch (400 ms after the last event, 1.5 s at most).
- Qt 6.12: `WebEngineProfilePrototype.instance()` is a function (the profile is created in `Component.onCompleted`); `WebEngineScript` is not creatable in QML (use `userScripts.collection`).
- Pi 5, 1080p, animated page: 1 pane 60 fps / 0.36 cores; 2 panes 49 fps / 0.66; 4 panes 37 fps / 0.97.

### Idle scenes and vector text (`textitem.py`, `qml/IdleView.qml`, `qml/idle/`, `qml/Identify.qml`)
- `VectorText` draws text as outlines built at 256 px (no hinting), so fractional CSS sizes are exact. Baseline as Blink: ascent and descent rounded half-up, half-leading floored, baseline rounded (`lineTop` + `lineHeight`). `shadowBlur` paints one blurred copy (the CSS glow); only `opacity` animates.
- On the own Qt build a variable font registered from a file exposes only its Regular instance: bold needs `setVariableAxis('wght', 700)`.
- The Welcome page's `span` rule also hits the IP value, which fades and blurs at 2 s; reproduced. `FxBlur.blurPerPx` 0.15 (mid-fade region SSIM 0.973 against 0.948 for 0.0625). Blur needs the OpenGL scene graph; the software backend shows the unblurred content.
- CEF draws the boot ring wedge with border-clip artefacts; the native view draws the clean wedge.
- SSIM: No Assets 0.9989; Welcome 0.995-0.996; boot 0.988 (software), 0.995-0.996 on a Pi 4 (GL); Identify 0.9957 (long name 0.9795). Pi 4 GL: Welcome 60 fps, 0.12 cores (0.17 with Wi-Fi); boot 60 fps, 0.11; No Assets 0.03.
- Bug found and fixed: item bounds were scaled by the pixel size instead of size/256 (items 16x too tall; a 1e9 pixel size made an 811520 px item and exhausted the RAM of a 31 GB PC).

### Image, video, audio (`imagecolor.py`, `audio.py`, `qml/{Image,Video,Audio}View.qml`)
- `ImageView`: picture rectangle pixel-snapped and drawn `Image.Stretch` in a clipped item (`PreserveAspectCrop` rounds the source rectangle: 0.6 px shift); bilinear `smooth` matches Chromium; decoded smaller only when the reduction exceeds 2x or the image is wider than 2048 px. Automatic background: mean of a 16x9 downsample (3 levels off Chromium on red for the test image).
- SSIM contain / cover / fill: software 0.99992 / 0.99987 / 0.99992; Pi 4 0.99964 / 0.99929 / 0.99941.
- Audio output is chosen by sink description (`QAudioDevice.description()` equals the PulseAudio description Chromium listed).
- Pi 4 (H.264 V4L2, desktop GL), cores / fps: 720p30 0.33 / 30; 1080p30 0.79 / 30; 1080p60 0.75 / 60 (scene 19-26 fps, cause unknown); 2160p30 software 3.9 / 21.8; HEVC 1080p30 0.37; VP9 1.42; AV1 1.43. Same as a plain `MediaPlayer`.

### Zero-copy video on the Pi 3 (`tools/qt-build/patches/qtmultimedia/`)
- `h264_v4l2m2m` of the Raspberry Pi FFmpeg build outputs `DRM_PRIME`; the patches import each frame's dma-buf as one EGLImage sampled as `GL_TEXTURE_EXTERNAL_OES` (VC4 has no single-channel textures). Per frame: DRM_PRIME, linear, one layer, YU12/YV12/NV12/NV21, OpenGL ES RHI, no earlier import failure; otherwise the copy path. `QT_FFMPEG_DISABLE_DRM_ZEROCOPY=1` disables it. External frames have no CPU planes.
- Pi 3, H.264 1080p30, ES 2.0: 30.6 fps, 0.23-0.33 cores against 0.97-1.03 unpatched (idle scene 0.11). Still frame SSIM 0.99996 (copy fallback 0.9999998).
- Pi 4/5 HEVC frames are SAND128 with a non-linear modifier and stay on the copy path.
- `build-qt.sh` applies the series once per source tree (marker files) and rebuilds the stage when the patch set changes.

### PDF (`pdf.py`, `qml/PdfView.qml`)
- Poppler in process (`gir1.2-poppler-0.18`, `python3-gi-cairo`, `python3-cairo`), pages cached as pane-sized WebP under `<cacheDir>/<content hash>/<set key>/<page>.webp`; written atomically; the old set is deleted after the new shown page is announced; budget per set max(4x PDF size, 2 MiB), shown and next pages kept; `prune(files)` removes the cache of PDFs left the playlist.
- Render 3-40 ms per page (amd64) against 270-1300 ms for `pdftoppm`; encode dominates. Lossless kept up to 3x the page share of the PDF size, else the smaller of lossless and lossy q92. Encrypted and damaged files report `failed(encrypted|damaged)`.
- SSIM, contain: slides 0.994, vector text 0.988 (glyph antialiasing), photo 0.995 (R 0.966, B 0.949, cause not found).

### Ticker (`ticker.py`, `qml/Ticker.qml`)
- `ticker.py` ports `ticker-core.js` (3000 random templates, 0 differences against node). Pages are drawn into tiles of at most 2048 px with 1 px padding; pages sit at `start - speed_px * t` in one stream per lane; `t` is a `FrameAnimation` clock.
- Chrome renders bold as the real wght 700 instance of `static/NotoSans.ttf` (advances equal to the font data); Qt gets the same through `setVariableAxis('wght', 700)`. Glyph origins are floored to a quarter pixel after a 0.22 bias (as Skia's sub-pixel grid). System Noto Sans static files on a PC replace the variable font: measure with a fontconfig file listing only DejaVu.
- The clock box is the widest row + 1.4 em + 1 px border; the minimum width never shrinks within one font size (reset on a font change). The page keeps `clockMinW` across a font change.
- SSIM: plain bar 0.990; two lanes with seconds 0.989; markup and decorations 0.986; 56 px `it-IT` 0.983 (residual: glyph phase 0.1-0.2 px). Pi 5: 60 fps, 0.03-0.1 cores.

### Integration (`native/app.py`, `stage.py`, `keyboard.py`)
- Selection: `UNITOTEM_VIEWER_BACKEND=native` or `viewer_backend` in the viewer settings; native is the default, `cef` selects the retired CEF viewer. `native/app.py` runs in the manager process: one `StageController` and `QQuickView` per output, commands handled like `unitotem_viewer/app.py::_handle_command`; `cdp.py` stays for focus, keys and language through the engine's debugging port (`NativeCdp`).
- A PDF Show (`/pdf-view?...`) becomes the `pdf` pane; `/uploaded/NAME` is read from the uploads directory, not over https. PDF cache `/var/lib/unitotem/pdf-cache` (`UNITOTEM_PDF_CACHE`), pruned from the playlists' PDFs at most once a minute (`pdf.prune_cache`).
- `bg_color: null` keeps the automatic background. A window reports its first frame after its first pane has loaded, so the boot splash stays until real content is drawn.
- Welcome Wi-Fi comes from `first_boot_extra()`, fetched again on every address change and first-boot Show.
- Keyboard: `KeyboardModel` + `Keyboard.qml`, layouts from `webui/src/keyboard` (a deb installs them under `unitotem_viewer/keyboard`); text goes through `Input.insertText` / `dispatchKeyEvent` to the page of the field that last took focus; hidden under the screensaver. The toggle button overlaps the ticker clock at bottom-right.
- Pi 5, 1080p, through the manager protocol (No Assets, image, H.264 720p30, PDF, web page, split layout with ticker, screensaver, keyboard toggle): image 0.00 cores, image + ticker 0.01, 720p30 software video 0.27 (12 s from `/proc/stat`). Not seen on a board: boot animation, first-boot Welcome with a real hotspot, touch input with the keyboard open.
- A ticker width taken with `tickerRect(bar=0)` is 0 and the bar disappears; the stage uses `bar=1`.

### Keyboard slot, auto-hide, load retry (`keyboard.py`, `retry.py`, `qml/{Keyboard,Ticker,WebView,Geometry}`)
- The keyboard button floats at `button_position` (56 px square, 12 px margin). When that square overlaps the ticker bar it becomes a slot of the bar: 56 px wide, bar-high, no own background, glyph in the bar's text colour at half the slot's smaller side. The slot is at the bar's start for `*-left` and at its end for every other position (a mid-bar slot would split the lanes). Lanes and clock shrink by the slot width with no gap. One decision point: `buttonSlot` in `Geometry.js`, mirrored by `keyboard.button_slot` (parity test in `test_native_layout.py`); `TickerEngine.setSlot(width, side)`.
- The panel hides after `IDLE_MS` = 60000 ms without input (key, touch or pointer movement over the panel, a focus report from the page, panel move or resize; a held key counts). The timer runs only while the panel is open; the toggle stays. `KeyboardIdle` wraps the pure `IdleTimeout` (injectable clock); `idleTimeoutMs` on the `Keyboard.qml` root is a test hook.
- `WebView.qml` retries a failed or blank page of the shown page (`LoadRetry`, `BlankWatch`). QtWebEngine reports every 4xx/5xx as `LoadFailedStatus` in domain 7 (`HttpStatusCodeDomain`) with the status as `errorCode`, with or without a body; `responseHeaders` reaches a Python slot as a dict (Retry-After readable), the QML object is opaque. Fast schedule 1 s doubling to 30 s, forever while the pane shows the page: Internal (not ERR_ABORTED), Connection, Certificate and Dns errors, HTTP 5xx, 408 and 429 (RFC 9110 15.6, 15.5.9; RFC 6585 4); Retry-After (RFC 9110 10.2.3) lengthens a fast delay up to the 30 s cap. Slow schedule 60 s, 120 s, 300 s (cap) for every other 4xx; connection errors never use it. Every delay varies by +-15 % (`LoadRetry.jitter`, injectable random in `RetryLogic`). Success, a new Show or a refresh resets both schedules; network return retries at once and restarts them.
- Blank page: 2 s after a successful load a script in the application world checks that the document is `html`, `body.innerText` is empty and no body element (script, style, template, noscript, link, meta excluded) has a non-zero rectangle; the page is then retried on the fast schedule. Any text, canvas, video, img, iframe, svg or sized element is not blank (an empty `height:100vh` container counts as filled). A new load, Show, refresh or the pane stopping cancels the check; a frozen pane is checked once active. `failed` is reported once per episode (`http 503`, `http 404 (slow retry)`, `blank page`).
- Network events: `QNetworkInformation` with the `networkmanager` backend (event driven over D-Bus, in `unitotem-qt6`); a change from Disconnected/Unknown to Local/Site/Online retries at once and restarts the backoff.
- Offscreen: the page loads 0.95-1.05 s after the server returns (1 s delay) and 0.01 s after a network-up event. Pi 5: a page whose server was down for about 35 s loaded 3.2 s after the server came back. Not verified: backend events on a real network cut, touch on the slot, the 60 s hide on touch hardware.

### Packages (2026-12-06)
- Qt Multimedia carries `patches/qtmultimedia` (DRM_PRIME zero copy). `unitotem-qt6` 6.12.1-1~unitotem3: amd64 84.3 MB deb, 313 MB installed with PySide6; arm64 74.5 MB deb, about 302 MB installed. amd64 imports QtQuick, QtMultimedia and QtWebEngineQuick and creates a `QMediaPlayer` in a clean trixie container.

### Pi 5 scene, 9:16 pane beside a ticker bar (2026-12-06)
- A Pi 5 at 1080p showed a web page (left), a 9:16 image pane (right) and a one-lane ticker bar with clock and keyboard slot, through the manager API with the native backend, and kept it through a reboot. The bar is 62 px (font 3 % = 32 px, 1 row, reserve mode), so the content is 1920x1018; a 9:16 pane needs the split ratio (1920 - 1018*9/16) / 1920 = 0.70175781; the image then fills 573x1018 px (within 1 px of 9:16, contain, no letterbox band, nothing cropped). Steady CPU 0.08 cores of 4 (15 s, ticker crawling, one page, one image).
- `Ticker/set_settings` replaces all settings (it is not a merge): send the full object.
- The own Qt tree must be first on `sys.path` (`use_own_qt()`, or `PYTHONPATH=/usr/lib/unitotem-qt/python` in a unit drop-in).
- The image's dpkg state has `libshiboken6-py3-6.8` with `libclang1-19` unmet, so `apt install` of new packages refuses: use `apt-get download` and `dpkg -i`. Do not install the plymouth theme deb on an A/B Pi: its trigger runs `update-initramfs`, which fails on the read-only `/boot/firmware` and regenerates `/boot/initrd.img` in the slot root.
- The toggle glyph is drawn by `qml/KeyboardIcon.qml` (outline and keys as rectangles on whole pixels, same stroke and same space to the keys on all four sides), not by the font character: the font glyph has thicker vertical strokes and lands on fractional positions.

## Comparison against the CEF stack, identical VMs (2026-12-06)
- Setup: VM-A runs the CEF viewer, VM-B the same image plus `unitotem-qt6`, `python3-unitotem-pyside6`, the Poppler GObject packages and a unit drop-in selecting the native backend with the own-Qt paths; both 1920x1080, same assets, same manager API calls. VM-B starts the native viewer at boot; the Plymouth to No Assets handover shows no black frame at 0.5 s sampling in either VM.
- Capture is `grim` of the compositor over ssh on both VMs. `virsh screenshot` of the native stack shows only part of the screen after a scene change (a DPMS off/on does not fix it; also with the Qt Quick software backend; cause not determined) and is not used. Same-stack noise: SSIM 1.000000, 0.0000 % different pixels.
- Results (luma SSIM): No Assets 0.9989; images with a fixed background 0.9984-0.9996 (Skia against Qt bilinear resampling, up to 3/255); signage video stills 0.9997-0.9998 (a colour-noise stress clip 0.9927 mp4 / 0.9852 webm); layouts (area, splits, nested splits) 0.998-0.9993; rotation 0.9976; screensaver 0.9987-0.99997; Welcome 0.995-0.996 phase-matched; boot splash 1.0000; PDF slides 0.9943, photo page 0.9955, A4 text contain 0.9877, fill 0.9775, cover 0.9452; ticker strips 0.94-0.996 and full frames 0.989-0.997 (glyph anti-aliasing, 0.25 px capture phase); Identify 0.9646; page with a text field 0.9850.
- Video: both stacks place and scale identically. With bt709-tagged clips the native path equals the source within 0.3/255 and CEF is about 3.3/255 low in blue; with untagged clips the native path reads mp4 and webm identically and CEF differs between them.
- Automatic bar colour: the native one equals the true mean within one level; CEF's canvas downscale deviates by up to 9/255 in one channel.
- Differences found: Identify drew DejaVu Sans Bold instead of Noto Sans Bold; idle pages (No Assets, Welcome) showed the keyboard button, which the CEF page hides; PDF cover is about 0.5 px off vertically; the text field of a web page uses a serif font in QtWebEngine where CEF uses DejaVu Sans. A bounding-box check on differences next to SSIM catches what a high SSIM hides (the 56 px button changes SSIM by 0.001).
- Not comparable: Welcome with Wi-Fi (no hotspot in a VM), the open keyboard panel (no touch device), animated video (no phase match across VMs), the native boot idle kind (the separate splash process draws it).
- `ReloadPage` -> `WindowState.reload_page` -> `StageController.reloadPane(pane)` -> signal `paneReload(pane)` -> `Pane.qml` calls `reload()` of the front web view (idle scenes, images, video and PDF are left alone). Pi 5: a click made the page's server see a new request within 4 s and the page's own timer restarted.

### Fixes from the VM comparison (2026-12-06)
- Identify: `Stage.qml` now instantiates `Identify.qml` (Noto Sans Bold through `TextMetrics.registerFont`); it drew plain Qt Text, so DejaVu Sans Bold. SSIM against CEF 0.9646 to 0.998.
- Keyboard toggle: hidden while every pane shows an idle page or the boot logo (`panesInert` in `Stage.qml`, bound to `Keyboard.inert`), as `data-inert` in `boot-screen.html`.
- PDF cover: the page canvas is floor(page x larger scale) px and the paper is centred at the fractional offset (A4 in 1920x1080: y = -817.5); contain and fill are unchanged.
- Web fonts: QtWebEngine's Standard font is the family of the Serif style hint (`QFont::defaultFamily()`), CEF falls back to sans. A page whose font families are all missing (for example `font: 20px Arial`) renders serif natively and sans in CEF; generic `sans-serif` and `serif` behave the same. QML `WebEngineSettings` has no font-family properties. Form controls (default family Arial, absent from the image) are set to `sans-serif` by a user script in a cascade layer (`unitotem-controls`) that every page rule overrides. The complete fix is a line in the qtwebengine patch series: the Standard default from the SansSerif style hint in `WebEngineSettings::initDefaults`.
- Packaging (amd64): the native viewer (web, image, PDF, video, keyboard) runs with only `PYTHONPATH=/usr/lib/unitotem-qt/python`; `LD_LIBRARY_PATH`, `QML_IMPORT_PATH`, `QML2_IMPORT_PATH`, `QT_PLUGIN_PATH` and `QTWEBENGINEPROCESS_PATH` are not needed.

### Boards: install, small text, Pi 4 scenes (2026-12-06)
- Installing the Qt and PDF packages on a running image: the image purges `libclang1-19` (`unitotem/stage1-packages.sh`) while `libshiboken6-py3-6.8` depends on it, so apt refuses every install. Download with `apt-get -d install` against a copy of `/var/lib/dpkg/status` that carries a stub for `libclang1-19` (the real status is untouched), then `dpkg -i --force-confold`. `dpkg -i plymouth-theme-unitotem` runs `update-initramfs`, whose `z50-raspi-firmware` hook fails on the read-only firmware partition and leaves `initramfs-tools` half configured.
- Small text (below 24 px, no shadow) is drawn as hinted glyphs at a whole pixel size (12.8 px becomes 13) with the FreeType v35 interpreter (`FREETYPE_PROPERTIES=truetype:interpreter-version=35`, set while Qt loads its first font and removed again so the web engine processes do not inherit it; v40 leaves vertical stems unhinted), origin and baseline on whole pixels; larger text and shadows stay scaled outlines. Before, a 12.8 px line on a Pi 3 had stems straddling two pixel columns (stem profile 52/240/148, and the glyph that looked bad changed with the layout); after, one column (237). Text is about 1-2 % narrower.
- `grim` on a Pi 3 shows a 1 px pattern with about 5 % mixing of neighbours (243/12 instead of 255/0) that the real display does not show: the screenshot is the compositor's composite, not the scanout. On a Pi 4 it is exact to plus or minus 2.
- Pi 4 (1080p, own Qt `unitotem3`, busy cores of 4 over 12 s): No Assets 0.02; images, PDF 0.02-0.04; web page (calendar) 0.12; ticker with one or two lanes and a clock 0.20-0.21 at 60 fps; H.264 720p/1080p30/1080p60 through the zero-copy path 0.20/0.20/0.63 cores but a solid red picture, so the zero-copy path is switched off outside the VC4 (`platform.limit_zero_copy`); with it off, 1080p30 is correct at 0.72 cores, 29.4 fps.
- The Pi 3's monitor was verified natively 1280x800 (1 px patterns sharp at 1280x800, blurred at 1280x768).
- `native/perf.py`: frame counter on `frameSwapped`, writes `<unix time> <id> <fps>` every 5 s to the file named by `UNITOTEM_NATIVE_PERF`; for measurements only, product code does not call it (wire it with a `sitecustomize.py` that calls `perf.install_import_hook()`).

