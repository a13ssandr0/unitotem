# Viewer

Local kiosk display of a node: one frameless fullscreen Qt Quick window per output on labwc (Wayland), a Qt boot splash handed over to it, web pages in QtWebEngine and a DevTools bridge to those pages. Package `unitotem-viewer` (needs `unitotem-manager` and `unitotem-node`). Manager side: `manager/webview/controller.py`. Design, decisions and measurements of the native components: [native-viewer.md](native-viewer.md).

Paths: relative to `unitotem-manager/`

## Files

| Path | Role |
|---|---|
| `manager/plugins/unitotem_viewer/__init__.py` | `PLUGIN`, `run_gui()`, headless wait, `request_quit()`, `use_own_qt()` |
| `.../native/` | The viewer: `app.py` (`NativeViewerApp`: windows, websocket client, command dispatch, splash hand-off), `stage.py`, `panes.py`, `layout.py`, `windows.py`, `qml/` (scenes), image, video, audio, PDF, ticker, keyboard, retry, benchmark: see [native-viewer.md](native-viewer.md) |
| `.../cdp.py` | `Cdp`: DevTools client of the web engine: focus, activity, drops, printing and cursor scripts injected in every frame, load-failure notifications, per-window language, typed text |
| `.../idle.py` | `IdleState`/`IdleWatch` (screensaver, idle refresh, scheduled refresh), `schedule_due()` (croniter) |
| `.../language.py` | `default_language()`: LC_ALL, LC_MESSAGES, LANG, `/etc/default/locale`; fallback `en-US` |
| `.../splash.py` | Qt splash per output, shown while the viewer starts |
| `.../bootsplash.py` | Standalone first-frame process, run as a script, not as part of the plugin package (QtGui only, no QtWidgets, no UniTotem imports; plus Pillow and `sdnotify`) |
| `.../boot.py` | Stops `unitotem-splash.service` through D-Bus |
| `.../output_transform.py` | Standalone script: applies saved modes, turns and mirrors with `wlr-randr` |
| `.../wayland.py` | `socket_available()` |
| `.../static/NotoSans.ttf` | Font of the scenes, the splash and the Plymouth theme |
| `.../static/bootsplash/` | Plymouth PNGs, copied by `debian/rules`; without it `bootsplash.py` reads `plymouth/unitotem/` |
| `.../keyboard/` | Keyboard layouts (copied from `webui/src/keyboard/` by `debian/rules`) |
| `debian/unitotem-viewer.unitotem-compositor.service` | labwc unit |
| `debian/unitotem-viewer.unitotem-splash.service` | splash unit (`PYTHONPATH=/usr/lib/unitotem-qt/python`: the own PySide6 is the only one on the image) |
| `debian/labwc-rc.xml` | Base labwc config, installed as `/usr/share/unitotem/xdg/labwc/rc.xml` |
| `debian/10-wayland.conf` | Drop-in of `unitotem-manager.service`, shipped by `unitotem-node` |
| `manager/webview/controller.py` | `WebviewManager`, `PlaylistLoop`, `show_payload()`: playlist assignments, per-window settings |

## How it works
Boot (order set by the image build):
- Plymouth shows the theme. Compositor `ExecStartPre`: `plymouth update --status="Starting compositor"`, 0.2 s pause (the theme paints on its next 50 Hz refresh), `plymouth deactivate` (5 s max), `/run/unitotem/xdg/output-pending`, empty node fragment of `rc.xml`. The retained last Plymouth frame shows "Starting compositor" (measured in VM).
- `ExecStart`: `labwc --merge-config` on tty1, `LIBSEAT_BACKEND=builtin`, `LANG=C`.
- `ExecStartPost`: waits up to 20 s for `wayland-0`, runs `output_transform.py`, kills `plymouthd`. It writes nothing to `/dev/fb0` or tty1: the retained frame stays until labwc and the Qt splash paint.
- `unitotem-splash.service` starts in parallel: `bootsplash.py` waits for the socket and for `output-pending` to vanish (3 s max), draws one fullscreen window per output, sends `READY=1` 300 ms later. Ring: 1 s per turn, 60 steps.
- The viewer stops `unitotem-splash.service` (`boot.stop_boot_splash()`, D-Bus `StopUnit`) only after its own Qt splash (`splash.py`, same look) is on screen, never earlier.
- Splash text: line 1 `Slot A: UniTotem <version>` (set by the initramfs), line 2 the unit status, replaced by each update; the Qt splash shows `Starting viewer` on line 2. Details: [boot.md](../system/boot.md#boot-continuity-plymouth-to-viewer).
- `unitotem-manager.service` starts after the compositor and `user@0.service`.

Viewer start (`run_gui`):
- Import of the native viewer fails or its scene is missing: `ready('no viewer')`, returns False before any display check.
- No socket: `ready('no display')`, polls every 5 s until a display appears or shutdown.
- `NativeViewerApp.__init__`: `QT_QPA_PLATFORM=wayland`, QtWebEngine initialised before the application object (`native/platform.py`, `native/webengine.py`), one splash per output painted before return (3 s max), `stop_boot_splash()`, `ready('first frame on screen')`.
- Web profile `/var/lib/unitotem/browser-qt` (a disk profile, `setOffTheRecord(False)`: without it the profile is off-the-record and keeps no login; persisted on DATA across A/B updates by `unitotem-persist-paths`), cache `/var/cache/unitotem-qt-web`; the node language goes into the engine's `Accept-Language` through `cdp.py`.
- One window per real screen; zero screens is valid; `quitOnLastWindowClosed=False`. The windows follow the screens as they are plugged and unplugged.
- WebSocket client to `wss://localhost:<port_secure>/remote`, `instance_id=local-webview`, retry every 3 s. `WebviewInfo` sent on connect and on every screen or window change (debounced 100 ms).
- DevTools (`cdp.py`, asyncio thread) attaches to the page targets through the remote debugging port of the engine (loopback, 9223) once the first web pane has told its port; it injects the focus, activity, no-print, no-drop, cursor and frame-cookie scripts into every frame of a page (`PAGE_SCRIPTS`) and auto-attaches iframes.
- Threads: commands go from the WS thread to the Qt thread by `Signal`. `Cdp` and `IdleWatch` run on the asyncio thread.
- First frame: the first pane reports `loaded`; the splash leaves 300 ms later. Safety net: all splashes close after 20 s.
- Shutdown: `request_quit()` quits `exec()`. If Qt ends the loop alone (compositor gone), `run_gui` raises `RuntimeError` so systemd restarts the service.

Runtime behaviour:
- Turn and mirror: `SetOrientation`/`SetFlip` update the window; the compositor is asked to transform the output (`unitotem_node.system.screens.wayland`) and the kernel command line is updated (`boot_orientation`). On failure the scene turns its content. `_OutputTurned` (seq-checked) sets `turned_by_output`.
- Idle: activity from the pages (`utActivity`, max 1/s per frame) and from the scene's own input. Screensaver: after `idle_timeout`, `showSaver`; touching the window ends it. Refresh after idle: reload of the web panes, only for windows without screensaver. Scheduled refresh: each minute matching `refresh_schedules`, independent of idle.
- On-screen keyboard (`native/keyboard.py`, `qml/Keyboard.qml`): a page reports text focus per frame; text goes to the page with `Input.insertText`/`dispatchKeyEvent`; the field rectangle places the keyboard; a `number` or `tel` field switches it to the numeric layout; it hides after 60 s without input.
- Asset swap: a web asset loads out of sight; the previous asset stays on screen until the new page has loaded, at most 10 s (`loadTimeoutMs`); a newer `Show` during the wait abandons the swap.
- The playlist sends `Show` when an asset starts and counts its duration from there: the load time of a web asset is part of that duration.
- A window with no assigned playlist plays the default playlist; the idle scenes (No Assets, Welcome) are shown only when what it plays has no enabled asset (or no default playlist exists). The boot logo is not left on screen. Window ids increase and are never reused: windows of a newly plugged screen match no assignment and play the default.
- Idle and boot scenes do not react to touch. A calibration overlay reads raw panel events in the node.
- Identify: an overlay over the whole window for 5 s: output name and `Screen N`. It turns and mirrors with the scene, takes no pointer events and does not end the screensaver.
- Screen labels: with more than one connected screen the idle scenes show `Screen N: <output>` under the IP; N is the screen's place in `WebviewInfo`, from 1.
- `Show` URLs of the manager are identifiers: `https://localhost/unitotem-no-assets` and `/unitotem-first-boot` select the idle scenes, `/pdf-view?file=&page=&fit=&bg=` the PDF pane, `/uploaded/NAME` is read from the uploads directory. The manager serves none of the first two or `/pdf-view` as pages.
- The engine's switches and GPU profiles: see `native/webengine.py` and `utils/system/gpu.py`; measurements in [native-viewer.md](native-viewer.md).

## Interfaces
Commands from the manager (`target`, `window_id`):

| target | fields |
|---|---|
| `Show` | src, container, fit, bg_color, volume, muted, zoom, allow_pinch_zoom, idle, pane |
| `SetAssetAudio` | volume, muted, pane |
| `SetWindowLayout` | area, tree |
| `SetTouchSetup` | state |
| `SetAudioOutput` | device |
| `SetOrientation` / `SetFlip` | orientation / flip |
| `SetScreensaver` | enabled, home_url, idle_timeout |
| `SetRefresh` | refresh_after_idle, refresh_schedules |
| `SetKeyboard` | enabled, button_position, layout |
| `SetTicker` / `TickerItems` | config / items |
| `SetLanguage` | language, reload |
| `ReloadPage` | window_id, pane |
| `Identify` | screen_name (null = every screen) |
| `AddWindow` | display, x, y, width, height |
| `RemoveWindow` | window_id |

- `Show.container`: index into `boot, web, image, video, audio` (-1 = probe). `fit`: `contain, cover, fill`. `zoom` clamped 0.25 to 5.0. `pane` None = main pane. `allow_pinch_zoom` (default off) lets the web pane pinch.
- Outgoing `WebviewInfo`: `screens[{index,name,x,y,width,height}]`, `windows[{window_id,screen_name,x,y,width,height,orientation,flip,turned_by_output}]`, `layout: true`. Outgoing `WindowReloaded {window_id}`.
- Incoming frames: JSON, or `b64(json).b64(signature)`.
- `ReloadPage {window_id, pane}`: reloads the web page of one pane (same URL, retry backoff reset, old frame kept until the new page paints). Sent by `Scheduler/reload_pages` to every pane that plays the playlist, only while its current asset is a web page. The playlist position stays and the asset's duration starts over (`AssetsManager.restart_current`). Calls within 1 s of the previous one for a playlist are ignored.
- Env: `WAYLAND_DISPLAY` (default `wayland-0`; absolute or relative to `XDG_RUNTIME_DIR`); `XDG_RUNTIME_DIR` (default `/run/user/0`); `UNITOTEM_GLES` (`0`/`1` forces the OpenGL ES context); `UNITOTEM_UPLOADS`, `UNITOTEM_PDF_CACHE`, `UNITOTEM_KEYBOARD_DIR` (paths); `JOURNAL_STREAM` (log lines prefixed `<4>`).
- Paths: `/run/unitotem/xdg/wayland-0`; `/run/unitotem/xdg/output-pending`; `/run/unitotem/labwc/node/labwc/rc.xml` (touch mapping fragment); `/usr/share/unitotem/xdg/labwc/rc.xml`; `/var/lib/unitotem/browser-qt`; `/var/cache/unitotem-qt-web`; `/var/lib/unitotem/pdf-cache`; `/usr/lib/unitotem-qt/python` (own PySide6).
- `output_transform.py [CONFIG_DIR]` (default `/etc/unitotem`): reads `viewer_settings.json` keys `modes` (applied only when the compositor lists the mode), `orientations`, `flips`, indexed `<viewer id>|<output name>` (`local-webview|<output>`); the mode and the transform of all outputs go in one `wlr-randr` call. Always exits 0. `viewer_settings.json` sits beside `assets.json` (`--assets_file`, default `/etc/unitotem/assets.json`). An unknown key in it (such as the retired `viewer_backend`) is ignored.
- Constants: CDP port 9223 (loopback); `APP_ID=org.unitotem.viewer`; `SPLASH_MAX_MS=20000`; `PRESENT_MS=300`.
- Screensaver `idle_timeout`: 5 to 86400 s, default 120. Refresh: 10 to 604800 s. Schedules: five cron fields.
- Language tag: `[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,3}`, max 35 chars. Stored in `viewer_settings.languages[<viewer>|<output>]`; `''` = node language.
- GPU profiles (`utils/system/gpu.py` `PROFILES`): `unknown`, `software`, `nvidia`, `vaapi`, `v4l2`, `pi`, `pi3`. Selected by `detect_gpu()`.
- Notifications: `viewer.load.<window>` (warning, audience scheduler) when a page cannot load; resolved when it loads.
- systemd: `unitotem-compositor.service` (Type=simple, Restart=always, RestartSec=3, TTYPath=/dev/tty1, RuntimeDirectory=unitotem); packaged disabled, the image enables it. `unitotem-splash.service` (Type=notify, NotifyAccess=main, TimeoutStartSec=120). `unitotem-manager.service` (Type=notify, TimeoutStartSec=300).
- D-Bus: `org.freedesktop.systemd1.Manager.StopUnit(unitotem-splash.service, replace)`.
- Exit: `run_gui` returns False (no libraries), True (shutdown while waiting), raises `RuntimeError` (display lost). `bootsplash.py` exits 1 without socket after 120 s.

## Rules and gotchas
- Compositor runs `LANG=C`: labwc reads touch matrices with `strtof`; a decimal comma drops the matrix.
- Plymouth: `plymouth deactivate`, never `plymouth quit` (puts the VT in text mode, console repaints over the frame).
- `bootsplash.py` exits with `os._exit(0)` on SIGTERM and SIGINT (Qt Wayland teardown segfaults); it runs as a `Type=notify` unit.
- Boot picture is one picture in three places (Plymouth theme, `bootsplash.py`, Qt splash through `bootsplash.artwork()`): change artwork only in `plymouth/generate-assets.py`. The caption layout is set in two places: the theme (line 2 step `2.0*PX`) and `bootsplash.py` (`CAPTION_*` constants, step `1.82*PX`); change both. The Plymouth font is generated from `static/NotoSans.ttf`.
- labwc keeps its default keybinds and mousebinds only while the config has no entry of its own: `debian/labwc-rc.xml` carries the keybind `W-F23` (the pointer hiding, see below) and a Root Press mousebind on Left so the file is never empty. An empty `<name>` element is a labwc error.
- Showing a Qt window is not painting it: the splash waits for the paint before the previous frame goes.
- `bootsplash.py` must not import the rest of UniTotem (runs as a script, starts in under a second).
- Qt must not quit on last window closed: a node with no screens keeps running.
- The web profile survives reboots and updates; the cache stays on the DATA side (`/var/cache/unitotem-qt-web`).
- Browser security notices (framing, mixed content, CSP) are not reported, only load failures.
- Screensaver windows are interactive: idle refresh skips them; scheduled refresh applies.
- Turn: the compositor turns the output when it can; the scene is the fallback. `turned_by_output` tells the scene which.
- Language: window choice overrides node language.
- Pages cannot print; `window.print` is a no-op; drops are cancelled unless the page handles them.
- Mouse pointer (`CURSOR_SCRIPT`, every frame of a web page): hidden from the start of each document, shown on the first `pointermove` of type mouse, hidden `CURSOR_HIDE_MS` (10 s) after the last one; a touch never shows it. The script runs before the document has a root element, so the style is mounted by a `MutationObserver` as soon as one exists. Test: `manager/tests/test_viewer_cursor.py` (Node, fake document).
- A page in a frame is cross-site to its parent, so the browser rejects a cookie it writes without `SameSite` (default Lax). The `document.cookie` setter of https frames adds `SameSite=None; Secure` to a cookie with no SameSite of its own (`FRAME_COOKIE_SCRIPT`; test `manager/tests/test_viewer_frame_cookie.py`).
- Compositor pointer: labwc draws its own pointer from its start until a client sets a cursor; with no pointing device the seat has no pointer capability, so no client ever does (field Pi nodes and the amd64 test PC; the DRM cursor plane is active, 64x64 at about 100,100, readable in `/sys/kernel/debug/dri/*/state`). Native fix, no theme: `debian/labwc-rc.xml` binds `W-F23` and every window rule (`identifier="*"`) to `HideCursor` (labwc 0.8.4 and later: hidden until a real pointer moves) and `WarpCursor` x=-1 y=-1 (moves it away to the corner: no hover effects). Debian 13 has labwc 0.8.3 without `HideCursor`: the amd64 images install `labwc 0.8.4-1~unitotem1` (`unitotem-manager/tools/build-debs.sh labwc`: Debian source 0.8.3-1, upstream 0.8.4 tarball, wlroots 0.18 as before; 0.8.4 also fixes the `<touch>` override with `--merge-config`); arm64 uses the Raspberry Pi archive's 0.20.x. `debian/labwc-autostart` (installed as `/usr/share/unitotem/xdg/labwc/autostart`) waits until `wlr-randr` lists an output (before that labwc draws the pointer again when the output appears), then `wtype -M logo -k F23 -m logo` presses the key once. The window rule covers every later map. The base config must not bind the same key twice: a duplicate of `W-F24` in a merged fragment lost to the first definition. A transparent cursor theme was rejected: it only hides the image. Measured: a Pi 3 (labwc 0.20.2) cursor plane active for the whole 28 s start without the rule, never with it; the amd64 test PC (0.8.3, HDMI capture) 104 frames with the pointer per compositor restart without, 0 with. Cold boot of image 2026.12~dev7 on the amd64 test PC (labwc 0.8.4-1~unitotem1, HDMI capture, 2026-11-28): 0 frames with the pointer in the whole boot. Cold boot of image 2026.12~dev6 on the amd64 test PC (labwc 0.8.3, HDMI capture, 2026-11-27): 0 frames with the pointer in the whole boot, top-left and bottom-right corner (2026.12~dev4: visible 0.4 s at the Qt splash). a Pi 4 test board (labwc 0.20.2, same image, DRM cursor plane sampled every 0.3 s after a compositor restart): the plane is active only in the first sample, then never. Test: `manager/tests/test_labwc_pointer.py`.

## Tests
- `python -m pytest manager/tests/test_viewer_lockdown.py manager/tests/test_viewer_fallback.py manager/tests/test_viewer_quit_early.py manager/tests/test_viewer_cursor.py manager/tests/test_viewer_frame_cookie.py manager/tests/test_viewer_bootsplash_text.py manager/tests/test_output_transform.py manager/tests/test_labwc_pointer.py` (repository root; no Qt needed).
- `manager/tests/test_native_*.py` need the own PySide6 (Qt 6.12) and run on a test PC or board; `manager/tests/test_touch_panel.py` also imports `idle.py`. `debian/tests/unit` runs the whole suite.
- Not unit tested: `splash.py`, `bootsplash.py`. These need a board with a compositor.

## Measurements with the earlier viewer (Chromium in CEF)

The sections up to "Web page load failure" are dated measurements taken with the CEF viewer that the native viewer replaced; they describe the hardware and the Chromium engine, and stay as the reference of the native comparison in [native-viewer.md](native-viewer.md). The tools they name that served only the CEF page (`viewer-swap-test.py`, `viewer-swap-trace.py`) and its RAM cache links were removed with it.

### Video decode measurements (`tools/decode-bench`, 2026-12-04)

`tools/decode-bench/decode-bench.py --host H --password-file F --videos DIR` plays the clips of `make-videos.sh` (the same moving picture in H.264 720p30, 1080p30, 1080p60, 2160p30, VP9, AV1 and HEVC at 1080p30) through the real viewer: a page served from the dev PC goes into a temporary playlist assigned to the first window, reports what Chromium says it can decode (`mediaCapabilities`, `canPlayType`) and, per clip after 1.5 s of start-up, the frames shown, `droppedVideoFrames` and the longest gap between two frames; the load is `/proc/stat` of the board once a second over ssh, as cores of the 4, against an idle baseline. The board needs a viewer window (a screen). `--no-remote-playback` sets `disableRemotePlayback` on the clips. Everything is put back at the end.

Software decode (the `pi` profile asks for no decode feature, the `pi3` profile runs without GPU), Chromium 147 in CEF, 1920x1080 screen (1280x800 on the Pi 3), cores in use net of idle, drops over 12 s:

| clip | Pi 3 B | Pi 4 8 GB | Pi 5 8 GB |
|---|---|---|---|
| H.264 720p30 | 28.7 fps, 14/357 dropped, 3.4 cores | 0/360, 0.87 | 0/360, 0.40 |
| H.264 1080p30 | 11.4 fps, 133/266 dropped, 3.7 | 0/360, 1.53 | 0/360, 0.67 |
| H.264 1080p60 | not run | 44.3 fps, 35/600 dropped, 3.5 | 59 fps, 0/720, 1.48 |
| H.264 2160p30 | not run | not run | 30 fps, 0/360, 2.37 |
| VP9 1080p30 | 12.4 fps, 138/277 dropped, 3.5 | 0/360, 1.82 | 0/360, 0.75 |
| AV1 1080p30 | not run | 0/361, 2.02 | 0/360, 0.76 |
| HEVC 1080p30 | not run | unplayable | unplayable |

Peak SoC temperature: Pi 3 64 C, Pi 4 45 C, Pi 5 51 C (no throttling seen). The Pi 3 cannot play 1080p; the Pi 4 plays 1080p30 and its limit is 1080p60; the Pi 5 plays 4K30. HEVC is refused by the demuxer (`DEMUXER_ERROR_NO_SUPPORTED_STREAMS`): `libcef.so` carries `V4L2VideoDecoder` and `V4L2StatelessVideoDecoder` but no HEVC platform decoder (`PlatformHEVCDecoderSupport` and any HEVC decoder name are absent), so no flag can enable it in this build. The Pi 5 has no H.264 decoder and no encoder, only `rpi-hevc-dec`.

Cast button: a `<video>` without `disableRemotePlayback` showed Chromium's cast overlay on a Pi 3 playing a clip; the attribute removes it (the viewer's video element has it since this date).

A board with no screen has no viewer window: force the connector with `video=HDMI-A-1:1920x1080@60D` on the slot's kernel command line. `hdmi_force_hotplug=1` in `config.txt` does nothing with KMS (measured on a Pi 4: the connector stayed disconnected without modes).

### Welcome page graphics profile (measured 2026-11-14)

Image 2026.11.53, NVIDIA 620 open on an RTX 2060 SUPER passed to a VM (4 vCPU), three outputs (2 x 3840x2160 at 60 Hz, 1 x 1920x1080 at 60 Hz), first-boot welcome page (`/unitotem-first-boot`, one OOPIF iframe per window). Tools: `tools/ubuntu-proto/kiosk-profile.py`, `tools/ubuntu-proto/welcome-ab.py` (DevTools on 9223: rAF cadence, browser trace, CPU of the display path), 10 s per phase.

| phase | CPU of the path (gpu + renderer + labwc) | raster ops / 10 s | draw+swap / 10 s |
|---|---|---|---|
| page as shipped | 62-67 % of one core (gpu 25-27, renderer 20-23, labwc 13) | 7200 | 1800 |
| `body` animation removed | 17 % (renderer 11, gpu 5) | 0 | 0 |
| gradient as a `transform` of a 400vw x 400vh layer | 53 % (gpu 17, renderer 14, labwc 13) | 29 | 1800 |

- Cause of the load: `body { background-size: 400% 400%; animation: gradient 5s ease infinite }` animates `background-position`, a paint property: every frame re-rasters the gradient (4 tiles per frame and window) and the compositor draws and swaps every output at 60 Hz for as long as the page is shown.
- rAF cadence of the page stays 60 fps (p50 16.7 ms, p95 16.8 ms); a few frames of 33-40 ms per 10 s in the shipped page (1-8 per window), 0-2 once the load is lower. Every vsync is swapped (1800 swaps for 3 windows x 600 frames): no systematic frame loss at the page or the swap level. Presentation on the panel was not measured.
- The compositor-only variant removes the raster but not the per-frame draw of a layer of 15360x8640 px; it saves about a fifth of the cost.
- `ease` applies to each of the two keyframe segments, so the gradient slows to a stop at 0, 50 and 100 % (inference from the CSS, not measured on screen).
- The wordmark ring of `boot-screen.html` rotates `steps(60)` over 3 s for 1080 degrees: 20 steps per second of 18 degrees each (stepped on purpose, see the comment in the page); on a GPU-composited output this is visibly coarse (inference from the CSS, not measured on screen).

### Asset swap measurements (Pi 3, before the fix)

Image to a web page (a university timetable monitor) on a Pi 3, before the asset swap of `Stage.show`: the iframe was shown at once.

- DOM: the old page was still shown 493 to 1591 ms after the image to web `show()`.
- Screenshots: the old page for about 0.15 s, then black for 0.5 to 2 s, then the new page.
- One run: the timetable page was not painted 2 s after its own `load` event.
- Sampling: rAF median 16.6 ms; a full-screen screenshot took about 0.5 s. The screenshot time bounds the precision of the screenshot timings (inference).

#### After the fix (Pi 3, three 70 s runs of `viewer-swap-trace.py --direct`)

- Image -> web: the web frame became visible at its load event (+10 ms) in 9 of 9 transitions; the old page was visible 0 ms and no frame had nothing visible. Screenshots at +0.1 to +1.5 s after `show()` show the image, never the old page.
- Load time after `show()`: a small static page 283-456 ms, a university timetable monitor page 1184-1308 ms. The previous asset stays that long; the web asset is on screen for its duration minus the load time (13.8 s of 15 s for the timetable page).
- The timetable page paints after its load event: black 0.3-0.8 s, blank to about 1.4-1.9 s, header, full table about 2.7 s after load. The swap waits for `load`, not for the first paint.

### Hardware decode and 4K60 (measured 2026-12-05)
Method: `tools/decode-bench`; the GPU profile was changed on the device for the test only (bind-mounted `gpu.py`, removed afterwards). Raw decode: `v4l2-ctl --stream-out-mmap` on `bcm2835-codec`, 360 frames, nothing else running.
- Gate: Chromium uses a V4L2 decoder only with the feature `AcceleratedVideoDecoder` (`AcceleratedVideoDecodeLinuxGL` and `...ZeroCopyGL` alone change nothing; the GPU process then opens no `/dev/video*`). The current arm64 `libcef.so` already contains the V4L2 H.264 and HEVC code: no rebuild is needed for HEVC.
- Pi 4, H.264 through the viewer with the feature on (`/dev/video10` open): 720p30 18.5 fps (0/274 dropped), 1080p30 12.8 fps (22/320 dropped, 1.2 cores): slower than software (30 fps, 0 dropped, 1.6 cores). The hardware is not the limit: raw 720p30 clip 122 fps, 1080p30 clip 56 fps. The stall of 2026-10-18 is now a slow path, not a hang. The `pi` profile stays without the feature.
- Pi 3, raw `bcm2835-codec`: 720p30 clip 62 fps, 1080p30 clip 28 fps (below real time). Not measured through the viewer (the Pi 3 viewer runs with `disable-gpu`).
- Pi 5, HEVC with the feature on: `canPlayType` answers `probably`, `powerEfficient` true (`rpi-hevc-dec` is listed), playback fails with `DECODER_ERROR_NOT_SUPPORTED` (`VideoDecoderPipeline` Initialize status 100). `rpi-hevc-dec` offers only the column formats `Nc12`/`NC12` and `Nc30`/`NC30` (128-byte columns) on its capture queue; `Fourcc::FromV4L2PixFmt` does not know them, so there is no output candidate. HEVC needs a Chromium patch (column format import or conversion to NV12); a CEF rebuild alone does not change it.
- Pi 4 HEVC (`rpi-hevc-dec`, same node type): not measured.
- 4K60: a Pi 4 needs `hdmi_enable_4kp60=1` (set in `[pi4]` since 2026-12-05); without it `wlr-randr --custom-mode 3840x2160@60` fails and 3840x2160@30 works. A Pi 5 accepts 3840x2160@60 with no option. A Pi 3 refuses every mode above 1080p: `vc4-drm: The core clock cannot reach frequencies high enough to support 4k @ 60Hz` (its EDID modes are filtered by the kernel).
- Forcing a 4K sink: copy a 4K EDID into `/sys/kernel/debug/dri/N/HDMI-A-1/edid_override`, write `on-digital` to the connector's `status`, restart `unitotem-compositor` (a running compositor does not rescan). Reset: write `reset` (not `echo reset` with a newline) to `edid_override`. Writing `detect` to `status` clears the cmdline force: write `on-digital` again.
- Software decode at 3840x2160@60 (12 s, cores net of idle), Pi 5: 720p30 0.34, 1080p30 0.70, 1080p60 54 fps 245/722 dropped 1.45, 2160p30 24 fps 91/360 dropped 3.5, VP9 1080p30 0.87, AV1 1080p30 0.86 (all 0 dropped except those named). Pi 4: every clip drops 33-39 % (about 21 fps, 1080p30 2.4 cores, 2160p30 9 fps, 3.8 cores): the compositor at 4K60 leaves no margin on a Pi 4. A Pi 4 at 1080p: see the table above.

### Transcoding speed (measured 2026-12-05)
Debian trixie `ffmpeg` 7.1.5 (arm64, from the archive, run from `/run`; the image already carries `libavcodec61`, so the package adds about 9 MB). Input clips: `tools/decode-bench` set (a mandelbrot test pattern, hard to encode). Manager stopped, output to tmpfs. Speed = encoded seconds per wall second (1.0 = real time). Software = `libx264 -preset veryfast -crf 23 -profile:v main`; hardware = `h264_v4l2m2m` (bcm2835-codec).

| Case | Pi 3 | Pi 4 | Pi 5 |
|---|---|---|---|
| HEVC 1080p30 to H.264 720p30 | 0.34x | 0.97x | 2.2x |
| HEVC 1080p30 to H.264 1080p30 | 0.22x | 0.59x | 1.4x |
| H.264 1080p60 to 1080p30 | 0.17x | 0.52x | 1.2x |
| H.264 1080p30 to 720p30 | 0.32x | 1.04x | 2.4x |
| H.264 2160p30 to 1080p30 | not run | 0.36x | 0.89x |
| VP9 1080p30 to H.264 1080p30 | not run | 0.65x | 1.4x |
| H.264 1080p30 to 720p, hardware | 0.64x | 1.8x | no encoder |
| H.264 1080p30 to 1080p, hardware | 0.79x | 1.4x | no encoder |

- Pi 5: no `/dev/video` encoder (`h264_v4l2m2m` fails to open a device); software is faster than real time down to 1080p.
- Hardware encode is faster than software on a Pi 3 and a Pi 4 but writes about 2.6x the bytes at the bitrate used (10.5 MB against 4.0 MB for the same 12 s clip at 720p; bitrate set by hand, quality not compared).
- A 10 minute clip needs about 10 minutes on a Pi 4 (software, 720p) and 30 minutes on a Pi 3.
- Check: the HEVC to H.264 720p30 file made this way plays on a Pi 3 in the viewer: 29.4 fps, 10/359 dropped, 3.1 cores.

### Upload check (2026-12-05)
- The rules come from `manager/utils/system/media_limits.py` (board class from the device tree, output size from the screens): per codec the (pixels, fps) combinations measured without dropped frames; `fail` is empty for every board (the native viewer plays every codec tried: see [format-matrix.md](format-matrix.md)).
- Header readers in the browser, measured on 16 files (MP4 with `moov` at the end and at the start, HEVC, VP9, AV1, MKV, 4K, MPEG-TS MPEG-2, AVI H.264/Xvid/MJPEG, WMV2/MSMPEG4v3, MOV MPEG-4, truncated, random bytes): Mediabunny reads MP4/MOV/WebM/MKV in 1-12 ms and 0.3-1 MB of an MP4 (4-5 MB of a WebM); it refuses AVI, WMV and MPEG-2 in TS and names no codec for MPEG-4 Part 2 in MOV. MediaInfo (2.6 MB WebAssembly) reads all of them; unrestricted it reads the whole of an H.264, VP9 or MKV file, so its read callback answers empty outside the first and last 2 MiB (same fields, 2.4 MB read of a 37 MB file). Truncated or random files read as nothing and upload without a dialog.
- Checked in the page on a Pi 5 (HEVC: dialog with "HEVC does not play on this device" and "Better: H.264, 1920x1080, 30 fps"; H.264 1080p30 and 2160p30, Xvid AVI: no dialog; two files at once: one dialog for the one that fails).

## Web page load failure and keyboard
- A web page that fails to load is retried by `native/retry.py` (backoff 1 s doubling to 30 s on network errors, 408, 429 and 5xx; 60/120/300 s on other 4xx; blank-page check; at once when the network returns). Details: [native-viewer.md](native-viewer.md).
- `cdp.py` raises the `viewer.load.<window>` notification for a failed document and resolves it when the page loads.
- The keyboard hides after 60 s without a key press, a touch on its panel or a change of the focused field; the toggle stays.
