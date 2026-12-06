# Viewer

Local kiosk display of a node: one frameless fullscreen CEF window per output on labwc (Wayland), a Qt boot splash handed over to it, and a DevTools bridge that drives the pages. Package `unitotem-viewer` (needs `unitotem-manager` and `unitotem-node`). Manager side: `manager/webview/controller.py`.

Paths: relative to `unitotem-manager/`

## Files

| Path | Role |
|---|---|
| `manager/plugins/unitotem_viewer/__init__.py` | `PLUGIN`, `run_gui()`, headless wait, `request_quit()` |
| `.../app.py` | `WebviewApp`: Qt (outputs, splash), CEF init and switches, WebSocket client, command dispatch, window lifecycle, hand-off to pages, GPU profile |
| `.../window.py` | `WebviewWindow` (CEF Views top-level per output), `PageCommands`, CEF delegates, output wait (`_DisplayWatch`) |
| `.../cdp.py` | `Cdp`: DevTools client, page scripts, bindings, load and exception notifications, per-window language |
| `.../idle.py` | `IdleState`/`IdleWatch` (screensaver, idle refresh, scheduled refresh), `schedule_due()` (croniter) |
| `.../keys.py` | Key policy `decide()`: pass, block, reload |
| `.../language.py` | `default_language()`: LC_ALL, LC_MESSAGES, LANG, `/etc/default/locale`; fallback `en-US` |
| `.../profile_prefs.py` | Kiosk preferences merged into `<profile>/Default/Preferences` |
| `.../splash.py` | Qt splash per output, shown before CEF starts |
| `.../bootsplash.py` | Standalone first-frame process, run as a script, not as part of the plugin package (QtGui only, no QtWidgets, no UniTotem imports; plus Pillow and `sdnotify`) |
| `.../boot.py` | Stops `unitotem-splash.service` through D-Bus |
| `.../output_transform.py` | Standalone script: applies saved modes, turns and mirrors with `wlr-randr` |
| `.../wayland.py` | `socket_available()` |
| `.../static/boot-screen.html` | Page of every window (`?window=N`): containers, panes, layout, screensaver, keyboard, ticker hooks |
| `.../static/NotoSans.ttf` | Font of the page |
| `.../static/bootsplash/` | Plymouth PNGs, copied by `debian/rules`; without it `bootsplash.py` reads `plymouth/unitotem/` |
| `.../requirements.txt` | PySide6-Essentials, sdbus, croniter |
| `debian/unitotem-viewer.unitotem-compositor.service` | labwc unit |
| `debian/unitotem-viewer.unitotem-splash.service` | splash unit |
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
- Qt import fails, or cefpython3 is missing (`cef` is None in `app.py`): `ready('no viewer')`, returns False before any display check.
- No socket: `ready('no display')`, polls every 5 s until a display appears or shutdown.
- `WebviewApp.__init__`: `QT_QPA_PLATFORM=wayland`, `QT_NO_GLIB=1`; one splash per output, painted before return (3 s max); `stop_boot_splash()`; `ready('first frame on screen')`.
- Profile `/var/lib/unitotem/browser` (persistent); stale `Singleton*` locks removed. `profile_prefs.apply()` writes kiosk prefs and `intl.accept_languages`. HTTP cache `/var/cache/unitotem-cef`; `link_ram_caches()` symlinks `BrowserMetrics`, `BrowserMetrics-spare.pma`, `GrShaderCache`, `ShaderCache`, `GraphiteDawnCache`, `Default/{GPUCache,DawnGraphiteCache,DawnWebGPUCache}` into `/var/cache/unitotem-cef/profile/` before CEF starts (a real directory of an older profile is deleted, the targets are recreated every start); CEF log: errors only, file `/var/cache/unitotem-cef/chrome_debug.log`; HTTP cache.
- `cef.Initialize`: `multi_threaded_message_loop=False`, `remote_debugging_port=9223`, locale `en-US`, context menu and downloads off, black background. GPU profile (`utils/system/gpu.py`) adds switches; explicit switches win.
- One window per real screen; zero screens is valid; `quitOnLastWindowClosed=False`.
- `WebviewWindow.show()`: waits for the `cef.Display` of the output name (observer when `Display.AddObserver` exists, else poll 150 ms x 40 = 6 s). Then a BrowserView on `boot-screen.html?window=N` in a frameless top-level, fullscreen on that display. After 6 s without a match the window is created unbound and goes fullscreen where the compositor places it.
- Page load end: queued JS flushed; navigation away from the page reverted; a reloaded page sends `WindowReloaded`.
- Renderer crash: reload after 200 ms, doubling, 10 s max. The new page has no keyboard focus: see Window and page.
- WebSocket client to `wss://localhost:<port_secure>/remote`, `instance_id=local-webview`, retry every 3 s. `WebviewInfo` sent on connect and on every screen or window change (debounced 100 ms).
- DevTools (`cdp.py`, asyncio thread): polls `/json/version`, attaches to page targets, enables Runtime, Page, Network, adds bindings, injects FOCUS, ACTIVITY, NO_PRINT, NO_DROP, CURSOR, FRAME_COOKIE scripts (`PAGE_SCRIPTS`), auto-attaches iframes. Target `?window=N` maps to window N. On page ready: keyboard, screensaver, ticker config re-applied, idle watch reset.
- Threads: commands go WS thread to Qt thread by `Signal`. `Cdp` and `IdleWatch` run on the asyncio thread.
- First frame: page calls `utFrame`; its splash leaves 300 ms later. Safety net: all splashes close after 20 s.
- Shutdown: `request_quit()` quits `exec()`, then `cef.Shutdown()`. If Qt ends the loop alone (compositor gone), `run_gui` raises `RuntimeError` so systemd restarts the service.

Runtime behaviour:
- Turn and mirror: `SetOrientation`/`SetFlip` update the window; `_turn_window` asks the compositor to transform the output (`unitotem_node.system.screens.wayland`) and updates the kernel command line (`boot_orientation`). On failure the page turns its content. `_OutputTurned` (seq-checked) sets `turned_by_output`.
- Idle: activity from `utActivity` (max 1/s per frame). Screensaver: after `idle_timeout`, `showSaver()`; `utSaver` `dismissed` ends it. Refresh after idle: `refreshPage()`, only for windows without screensaver. Scheduled refresh: each minute matching `refresh_schedules`, independent of idle.
- Keys: `keys.decide()` in `OnPreKeyEvent`; reload keys call `refreshPage()`.
- On-screen keyboard: page reports text focus per frame; text sent with `Input.insertText`/`dispatchKeyEvent`; field rectangle places the keyboard.
- The keyboard opens by itself when a text field gets focus in any frame and closes when focus leaves, unless the visitor opened it with the button; a `number` or `tel` field switches it to the numeric layout (`utKeyboard.focusChanged`).
- Screensaver layering (interactive windows): the home page is the base layer and `#stage` (playlist) an overlay hidden until idle, covering the whole window including the margin colour. A shield above everything swallows the first touch (it ends the screensaver) and stays a moment so the compatibility mouse events that follow do not reach the page. The keyboard layer is hidden under the screensaver.
- Asset swap (`Stage.show` in `boot-screen.html`): a web asset loads into the single web iframe out of sight (`display: block`, `visibility: hidden`, `position: absolute` at 0,0, so it is laid out at full size; never `display: none`, which lays it out at 0x0). The previous asset (image, video, boot) stays on screen until the iframe `load` event, at most `WEB_LOAD_MS` (10 s); then it is revealed anyway. A newer `show()` (`seq`) during the wait abandons the swap. `hideAll()` resets visibility and position. The pane backdrop changes at the swap, not before.
- Web to web: the same iframe stays visible and navigates at once (Chromium keeps painting the old document until the new one commits).
- `Stage.current` is set at the start of `show()` and describes the requested asset, the one about to be on screen. `refreshPage` re-navigates it, `inert` and `touch-action` follow it, and `syncMedia` pauses a video still on screen during the load wait (at most 10 s).
- The playlist sends `Show` when an asset starts and counts its duration from there: the load time of a web asset is part of that duration.

Window and page:
- Window commands wait for the page LOAD (`_page_loaded`, set on `OnLoadEnd` of the main frame). `OnBrowserCreated` comes before the page exists: a `Show` sent there hit the blank document and was lost.
- A replaced renderer starts without keyboard focus (`document.hasFocus()` false). `SetFocus`, `RequestFocus` and `Activate` do not restore it: `refocus()` hides and shows the window, then activates and requests view focus (300 ms after the load). A plain reload keeps the focus.
- A window with no assigned playlist plays the default playlist; the idle page is shown only when what it plays has no enabled asset (or no default playlist exists). The boot logo is not left on screen. Window ids increase and are never reused: windows of a newly plugged screen match no assignment and play the default.
- Pages that are only looked at do not react to touch: `.pane.inert` (no pointer events, no touch action, no selection) is set by `Stage.show` for idle and boot assets; `body[data-inert]` hides the keyboard button and panel. A calibration overlay is built the same way: it reads raw panel events in the node.
- CEF paints opaque white before a document loads: the application and per-browser `background_color` are `0xFF000000`, so a new window shows no white flash.
- Occlusion handling is off (`disable-backgrounding-occluded-windows`, `disable-renderer-backgrounding`, features `CalculateNativeWinOcclusion` and `NativeWindowOcclusion`): Chromium otherwise stops painting a window covered by the Qt splash, the page never draws and the splash never leaves. The splash closes on the page's `utFrame`.
- DevTools bindings are window globals: `utSaver`, `utKey`, `utFocus`, `utActivity`, `utFrame`. Page functions must not reuse these names.
- Identify: `identify()` in `boot-screen.html` shows an overlay (`#identify`) over the whole content for 5 s: output name and `Screen N`. It is in the content, so it turns and mirrors with the page; it has no pointer events and does not end the screensaver.
- Screen labels: with more than one connected screen the idle pages (no-assets, first-boot) show `Screen N: <output>` under the IP. The address carries `?screen=<name>&index=<N>` and is served on loopback only (`/unitotem-{page}`). N is the screen's place in `WebviewInfo`, from 1. A change in the screen count sends the idle pages again. With one screen the pages are byte-identical to the earlier ones (golden fixtures in `manager/tests/fixtures/idle-pages`).

Profile and switches:
- Kiosk preferences (password manager, profile and card autofill, translation off; notifications, geolocation, popups blocked) are merged into `<profile>/Default/Preferences` by `profile_prefs.apply()` before `cef.Initialize`. CEF reads Chrome enterprise policies only when the application names a policy directory, which cefpython does not expose.
- cefpython has no `accept_language_list` setting (passing it raises `Invalid appSettings key` and crash-loops the manager). `locale` is `en-US`; the node language goes into the profile preference `intl.accept_languages`.
- `disable-web-security` needs an explicit `user-data-dir`, else Chromium logs an error and ignores the switch: `cache_path` is passed as `user-data-dir`.
- `disable-component-update` and `disable-background-networking` keep the persistent profile small (no unused component downloads, about 75 MB).
- `persist_session_cookies=True`: cookies without an expiry date (most logins) survive a browser exit. Cookies are credentials: the profile is not part of the backup.
- `enable-features=ResamplingInputEvents` turns on `InputEventPrediction` (Kalman predictor of pointer moves) so a dragged keyboard does not trail the finger.
- X-Frame-Options and `frame-ancestors` refusals are overridden by the `unitotem-allow-framing` switch of the patched CEF. `Fetch.enable` at the Response stage with `continueResponse` cannot do it: the out-of-process iframe target attaches only after the commit.
- Camera and microphone capture (`enable-media-stream`, `auto-accept-camera-and-microphone-capture`) is unverified on hardware.

GPU profiles and cost:
- `pi` sets `use-gl=angle` and `use-angle=gles` (ANGLE on Mesa GLES): without them the GPU process dies at start ("GLES3 is unsupported") and everything is software (7 fps against 44 fps on a Pi 4). It sets `webgl-antialiasing-mode=none`: default WebGL MSAA halves full-canvas redraw on the V3D (33 against 60 fps at about 1080p). `implicit` makes every `getContext()` return null while a `requestAnimationFrame` counter still runs. Video decode features stay out: see [cef.md](cef.md).
- `pi3` (device-tree model `Raspberry Pi 3*` or `Raspberry Pi Zero 2*`, DRM `vc4` without `v3d`) sets `disable-gpu`. VC4 (V3D 2.1) offers GLES 2.0 / GL 2.1 only; Chromium 147 requests an ES 3.0 context in the GPU process (`eglCreateContext ES 3.0 failed with error EGL_BAD_ATTRIBUTE`, `ES version fallback is disabled`) and ANGLE cannot emulate ES 3 on it, so hardware GL does not work on this chip. Measured on a Pi 3 B (Mesa 26.2, 1280x800, full-screen canvas 2D animation with 300 sprites, 20 s): `use-angle=gles`, `use-angle=gl-egl`, `MESA_GLES_VERSION_OVERRIDE=3.0` all end in `gl=disabled`, `gpu_compositing=disabled_software`, 16 fps at 182% of one core; `disable-gpu` gives the same result (`enable-low-end-device-mode` too) without the failing GPU-process starts and their error log; `use-angle=swiftshader` + `enable-unsafe-swiftshader` enables compositing/WebGL on the CPU but is slower (7 fps at 289%, WebGL 2 1.7 fps at 328%, 90 MB less free memory). An idle page costs about 2% of a core in every variant. Keep pages on the Pi 3 light (static layouts, few animated layers).
- Without a working GPU Chromium composites on the CPU (`gpu_compositing` disabled_software) and an idle kiosk costs about a core. This is not a busy loop and is fixed by the GPU (firmware, driver, `gpu.py` profile), not by the page. The cost of an animation grows with animated layers, surface and frame rate; compare before and after on the same machine only.
- `boot-screen.html` animates only `opacity` and `transform`: a paint-property animation (text-shadow glow, ring rotation) cost about 200 % of a core at 5120x2160 on software compositing. When a CSS rule seems not to apply, check `document.getAnimations()` or the computed style: equal specificity loses on source order (hence `.loader.halo::before`).
- Boot screen wordmark: `UniT`, two non-breaking spaces, `tem`; the gap holds a ring spinner (white ring, one arc `border-bottom-color: #FF3D00`, not the web UI blue) inside a pulsing `.glow` copy of the wordmark. No letter-spacing.
- The page reports its first frame (`utFrame`) only after `NotoSans.ttf` has loaded (`document.fonts.load`, at most 3 s, the font is also preloaded): the ring is plain CSS and the wordmark is text in a web font, so an earlier report made the viewer drop its splash while only the ring was drawn, and the text appeared a moment later. Measured with Chromium and the font delayed by 600 ms: before, the first frames held the ring alone (899 lit pixels against about 9000 with the text); after, the frame is reported 92 ms after the font arrived.
- Letterbox colour is the average of a 16x9 canvas (`getImageData(0, 0, 16, 9)`); a 1x1 downscale returned white on the Pi.
- Autoplay restarts media on `load()`: the page pauses media when the stage is hidden.

On-screen keyboard (`webui/src/keyboard.js`, loaded by the page):
- Keys type on RELEASE: `wireKeys` handles pointer events, simple-keyboard only draws. Key buttons cancel `touchstart` so the field keeps the focus, and a cancelled `touchstart` also cancels the synthesised click: use pointer events. CDP mouse tests hide this; test real touch with a uinput multitouch device. Long press (380 ms) opens the variants; backspace repeats; shift twice is caps lock.
- Drag changes only a `translate3d` of the panel; position and size are written at the end of the gesture (writing them on every pointer event relaid out the key grid). The pointer passes through a 1 Euro filter because a still finger plus input prediction jumped.
- Placement: a touch on a text field puts the keyboard just below the field (above when there is no room). The field rectangle comes from the frame focus script; for out-of-process frames `cdp._place_keyboard` finds the iframe with `DOM.getFrameOwner` and converts with `utKeyboard.placeNear`. A touch on a field that already has the focus reopens the keyboard: the `pointerup` re-report carries `touch` true and `_on_focus_changed` lets it through.
- Layout setting: a language id (`it`, `pt-BR`) or `lang/variant` (`de/de_neo2`); the old layout names still map to a language (`webui/src/keyboard-layouts.js`).
- Layouts come from AOSP LatinIME (Apache-2.0): `tools/keyboard/aosp_layouts.py` reads its tablet (`xml-sw600dp`) keyboards, more-keys tables and symbols pages into `webui/src/keyboard/` (one JSON per language, `symbols.json` shared, `NOTICE`). A PC-style number row from AOSP `pcqwerty` sits on top; `keyboard.js` stretches short rows to the full width and adds the arrow keys and the digit pad.

## Interfaces
Commands from the manager (`target`, `window_id`):

| target | fields | page call |
|---|---|---|
| `Show` | src, container, fit, bg_color, volume, muted, zoom, allow_pinch_zoom, idle, pane | `show(...)` |
| `SetAssetAudio` | volume, muted, pane | `setAssetAudio` |
| `SetWindowLayout` | area, tree | `setWindowLayout` |
| `SetTouchSetup` | state | `touchSetup` |
| `SetAudioOutput` | device | `setAudioOutput` |
| `SetOrientation` / `SetFlip` | orientation / flip | `setOrientation`, `setFlip` |
| `SetScreensaver` | enabled, home_url, idle_timeout | `applySaver`, `showSaver` |
| `SetRefresh` | refresh_after_idle, refresh_schedules | `refreshPage` |
| `SetKeyboard` | enabled, button_position, layout | `applyKeyboard` |
| `SetTicker` / `TickerItems` | config / items | `applyTicker` |
| `SetLanguage` | language, reload | `Emulation.*` overrides, `refreshPage` |
| `Identify` | screen_name (null = every screen) | `identify(name, caption, 5000)` |
| `AddWindow` | display, x, y, width, height | new window |
| `RemoveWindow` | window_id | close |

- `Show.container`: index into `boot, web, image, video, audio` (-1 = page probes). `fit`: `contain, cover, fill`. `zoom` clamped 0.25 to 5.0 (also in the page, since it ends in a division). `pane` None = main pane. `allow_pinch_zoom` (default off) becomes `touch-action` on the pane frame, intersected with the content's own `touch-action`: `pan-x pan-y` forbids pinch whatever the page says; `auto` leaves it to the page.
- Outgoing `WebviewInfo`: `screens[{index,name,x,y,width,height}]`, `windows[{window_id,screen_name,x,y,width,height,orientation,flip,turned_by_output}]`, `layout: true` (viewers without it are driven as one pane). Outgoing `WindowReloaded {window_id}`.
- Incoming frames: JSON, or `b64(json).b64(signature)`.
- Env: `WAYLAND_DISPLAY` (default `wayland-0`; absolute or relative to `XDG_RUNTIME_DIR`); `XDG_RUNTIME_DIR` (default `/run/user/0`); `UNITOTEM_NO_SCANOUT_BUFFERS` (set by the viewer with `setdefault` on the `pi` GPU profile); `UNITOTEM_CEF_SWITCHES` (`name=value;name2`); `JOURNAL_STREAM` (log lines prefixed `<4>`).
- Paths: `/run/unitotem/xdg/wayland-0`; `/run/unitotem/xdg/output-pending`; `/run/unitotem/labwc/node/labwc/rc.xml` (touch mapping fragment); `/usr/share/unitotem/xdg/labwc/rc.xml`; `/var/lib/unitotem/browser`; `/var/cache/unitotem-cef`.
- `output_transform.py [CONFIG_DIR]` (default `/etc/unitotem`): reads `viewer_settings.json` keys `modes` (applied only when the compositor lists the mode), `orientations`, `flips`, indexed `<viewer id>|<output name>` (`local-webview|<output>`); the mode and the transform of all outputs go in one `wlr-randr` call. Always exits 0. `viewer_settings.json` sits beside `assets.json` (`--assets_file`, default `/etc/unitotem/assets.json`).
- Constants: CDP port 9223 (loopback); `APP_ID=org.unitotem.viewer`; window title `unitotem-<window_id>`; `SPLASH_MAX_MS=20000`; `PRESENT_MS=300`.
- Screensaver `idle_timeout`: 5 to 86400 s, default 120. Refresh: 10 to 604800 s. Schedules: five cron fields.
- Language tag: `[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,3}`, max 35 chars. Stored in `viewer_settings.languages[<viewer>|<output>]`; `''` = node language.
- GPU profiles (`utils/system/gpu.py` `PROFILES`): `unknown`, `software` (no extra switches), `nvidia`, `vaapi`, `v4l2`, `pi`, `pi3`. Selected by `detect_gpu()`.
- Notifications: `viewer.load.<window>` (warning, audience scheduler) when a page cannot load; `viewer.page.<window>` (error, audience admin) for exceptions in the viewer's own `file://` page.
- systemd: `unitotem-compositor.service` (Type=simple, Restart=always, RestartSec=3, TTYPath=/dev/tty1, RuntimeDirectory=unitotem); packaged disabled, the image enables it. `unitotem-splash.service` (Type=notify, NotifyAccess=main, TimeoutStartSec=120). `unitotem-manager.service` (Type=notify, TimeoutStartSec=300).
- D-Bus: `org.freedesktop.systemd1.Manager.StopUnit(unitotem-splash.service, replace)`.
- Exit: `run_gui` returns False (no libraries), True (shutdown while waiting), raises `RuntimeError` (display lost). `bootsplash.py` exits 1 without socket after 120 s.
- Notable switches: `ozone-platform=wayland`, `remote-debugging-address=127.0.0.1`, `user-data-dir`, `disable-web-security`, `allow-file-access-from-files`, `unitotem-allow-framing`, `ignore-certificate-errors-spki-list` (own certificate), `ignore-certificate-errors` (only with `allow_insecure_certs`), `enable-media-stream`, `auto-accept-camera-and-microphone-capture`, `deny-permission-prompts`, `hide-scrollbars`, `enable-features=ResamplingInputEvents`, `disable-background-networking`, `disable-component-update`.
- Key policy: F5 and Ctrl+R reload; F1 to F24 blocked; Alt combinations blocked; Ctrl+A/C/V/X/Y/Z and editing keys pass; other Ctrl combinations blocked; Ctrl+Shift+editing letter blocked except Ctrl+Shift+Z. Plain keys and Shift combinations pass.

## Rules and gotchas
- Compositor runs `LANG=C`: labwc reads touch matrices with `strtof`; a decimal comma drops the matrix.
- Plymouth: `plymouth deactivate`, never `plymouth quit` (puts the VT in text mode, console repaints over the frame).
- `multi_threaded_message_loop` stays False on Linux (Windows-only: a no-op here, nothing pumps CEF, blank page). `external_message_pump=True` made no measurable difference. CEF is pumped by a 10 ms QTimer with `cef.MessageLoopWork`; `QT_NO_GLIB=1` avoids a full-core spin.
- Shutdown: CEF resets SIGINT to `SIG_DFL` and blocks it in its threads, so only SIGTERM reaches the Python handler; the unit must not set `KillSignal=SIGINT`. A 200 ms `QTimer` with a no-op slot forces CPython to re-enter bytecode so signal handlers run; without it SIGTERM shutdown hangs until systemd SIGKILL.
- `bootsplash.py` exits with `os._exit(0)` on SIGTERM and SIGINT (Qt Wayland teardown segfaults); it runs as a `Type=notify` unit.
- Boot picture is one picture in three places (Plymouth theme, `bootsplash.py`, Qt splash through `bootsplash.artwork()`): change artwork only in `plymouth/generate-assets.py`. The caption layout is set in two places: the theme (line 2 step `2.0*PX`) and `bootsplash.py` (`CAPTION_*` constants, step `1.82*PX`); change both. The Plymouth font is generated from the viewer's `static/NotoSans.ttf`.
- labwc keeps its default keybinds and mousebinds only while the config has no entry of its own: `debian/labwc-rc.xml` carries the keybind `W-F23` (the pointer hiding, see below) and a Root Press mousebind on Left so the file is never empty. An empty `<name>` element is a labwc error.
- Showing a Qt window is not painting it: the splash waits for the paint before the previous frame goes.
- A window is a CEF Views top-level; CEF cannot be embedded in a Qt window on Wayland.
- `bootsplash.py` must not import the rest of UniTotem (runs as a script, starts in under a second).
- Qt must not quit on last window closed: a node with no screens keeps running.
- Browser profile survives reboots and updates; the cache stays in RAM.
- Browser security notices (framing, mixed content, CSP) are not reported, only load failures.
- Framing refusals are overridden only by the patched CEF (`unitotem-allow-framing`); `UNITOTEM_NO_SCANOUT_BUFFERS` also needs the patched build (see [cef.md](cef.md)).
- Screensaver windows are interactive: idle refresh skips them; scheduled refresh applies.
- Turn: the compositor turns the output when it can; the page is the fallback. `turned_by_output` tells the page which.
- Language: window choice overrides node language; the node language is written into the profile at every start.
- The page is `file://`; `disable-web-security` is deliberate (scheduled images are drawn into canvases for the average colour).
- Pages cannot open popups or print; `window.print` is a no-op; drops are cancelled unless the page handles them.
- Mouse pointer (`CURSOR_SCRIPT`, every frame): hidden from the start of each document, shown on the first `pointermove` of type mouse, hidden `CURSOR_HIDE_MS` (10 s) after the last one; a touch never shows it. The script runs before the document has a root element (`document.head` and `documentElement` are `null`), so the style is mounted by a `MutationObserver` as soon as one exists; mounting it at once threw `Cannot read properties of null (reading 'append')` and left the pointer visible from boot (found with DevTools on a Pi 3: the exception in the page). Test: `manager/tests/test_viewer_cursor.py` (Node, fake document).
- Compositor pointer: labwc draws its own pointer from its start until a client sets a cursor; with no pointing device the seat has no pointer capability, so no client ever does (field Pi nodes and the amd64 test PC; the DRM cursor plane is active, 64x64 at about 100,100, readable in `/sys/kernel/debug/dri/*/state`). Native fix, no theme: `debian/labwc-rc.xml` binds `W-F23` and every window rule (`identifier="*"`) to `HideCursor` (labwc 0.8.4 and later: hidden until a real pointer moves) and `WarpCursor` x=-1 y=-1 (moves it away to the corner: no hover effects). Debian 13 has labwc 0.8.3 without `HideCursor`: the amd64 images install `labwc 0.8.4-1~unitotem1` (`unitotem-manager/tools/build-debs.sh labwc`: Debian source 0.8.3-1, upstream 0.8.4 tarball, wlroots 0.18 as before; 0.8.4 also fixes the `<touch>` override with `--merge-config`); arm64 uses the Raspberry Pi archive's 0.20.x. `debian/labwc-autostart` (installed as `/usr/share/unitotem/xdg/labwc/autostart`) waits until `wlr-randr` lists an output (before that labwc draws the pointer again when the output appears), then `wtype -M logo -k F23 -m logo` presses the key once. The window rule covers every later map. The base config must not bind the same key twice: a duplicate of `W-F24` in a merged fragment lost to the first definition. A transparent cursor theme was rejected: it only hides the image. Measured: a Pi 3 (labwc 0.20.2) cursor plane active for the whole 28 s start without the rule, never with it; the amd64 test PC (0.8.3, HDMI capture) 104 frames with the pointer per compositor restart without, 0 with. Cold boot of image 2026.12~dev7 on the amd64 test PC (labwc 0.8.4-1~unitotem1, HDMI capture, 2026-11-28): 0 frames with the pointer in the whole boot. Cold boot of image 2026.12~dev6 on the amd64 test PC (labwc 0.8.3, HDMI capture, 2026-11-27): 0 frames with the pointer in the whole boot, top-left and bottom-right corner (2026.12~dev4: visible 0.4 s at the Qt splash). a Pi 4 test board (labwc 0.20.2, same image, DRM cursor plane sampled every 0.3 s after a compositor restart): the plane is active only in the first sample, then never. Test: `manager/tests/test_labwc_pointer.py`.
- Web asset swap: the iframe is reused, so before the fix it still held the previous web document, and `show()` displayed it at once: old page, then black, then the new page. Web assets now load out of sight first (see Runtime behaviour); measurements in [Asset swap measurements](#asset-swap-measurements-pi-3-before-the-fix).
- A page in a frame is cross-site to the window document, so the browser rejects a cookie it writes without `SameSite` (default Lax). The `document.cookie` setter of https frames adds `SameSite=None; Secure` to a cookie with no SameSite of its own (`FRAME_COOKIE_SCRIPT`). Measured on a Pi 3 with a university timetable monitor page (the page keeps its language in such a cookie and reloads itself when the cookie is missing): 11 reloads in 40 s (a reload every 3.5 s, the renderer at 100% of a core) before, none in 50 s after. Cause found with DevTools: `Network.requestWillBeSent` initiator stack (script and column) of the Document request, and `Network.getCookies`.

## Tests
- `python -m pytest manager/tests/test_viewer_profile.py manager/tests/test_viewer_lockdown.py manager/tests/test_viewer_turn.py manager/tests/test_output_transform.py manager/tests/test_identify_pages.py` (repository root).
- `manager/tests/test_touch_panel.py` also imports viewer code. `debian/tests/unit` runs the whole suite.
- Not unit tested: `app.py`, `window.py`, `cdp.py`, `bootsplash.py`, `splash.py`. These need a board with a compositor (`tools/cef-wayland-tests/`, `tools/ui-panes.py` for the page).
- Asset swap, headless: `cd unitotem-manager && .venv/bin/python tools/viewer-swap-test.py [PAGE] [--slow] [--tmp-root DIR] [--chrome PATH]`. Headless Chrome over CDP and a local HTTP server. Asserts: image to web never shows the iframe before its load event; a pending swap is abandoned by a newer asset; with `--slow`, a page held for 15 s is revealed after about 10 s and the image stays visible. Not in pytest (needs Chrome). Exit 0 pass, 1 assertion failed, 2 could not run.
- Asset swap, on a node: `tools/viewer-swap-trace.py --direct --out-dir DIR [--prefix P] [--window N] [--seconds 70] [--offsets 0.3,1,2,4] [--no-screenshots]`, run on the node against DevTools at `127.0.0.1:9223`. It records every `show()` call, the container visibility, the web frame and screenshots after each image to web transition; it only observes. The node's sshd forbids tunnels, so the tunnel mode (`--host`, `--password-file`) is not usable there.

## Video decode measurements (`tools/decode-bench`, 2026-12-04)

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

## Welcome page graphics profile (measured 2026-11-14)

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

## Asset swap measurements (Pi 3, before the fix)

Image to a web page (a university timetable monitor) on a Pi 3, before the asset swap of `Stage.show`: the iframe was shown at once.

- DOM: the old page was still shown 493 to 1591 ms after the image to web `show()`.
- Screenshots: the old page for about 0.15 s, then black for 0.5 to 2 s, then the new page.
- One run: the timetable page was not painted 2 s after its own `load` event.
- Sampling: rAF median 16.6 ms; a full-screen screenshot took about 0.5 s. The screenshot time bounds the precision of the screenshot timings (inference).

### After the fix (Pi 3, three 70 s runs of `viewer-swap-trace.py --direct`)

- Image -> web: the web frame became visible at its load event (+10 ms) in 9 of 9 transitions; the old page was visible 0 ms and no frame had nothing visible. Screenshots at +0.1 to +1.5 s after `show()` show the image, never the old page.
- Load time after `show()`: a small static page 283-456 ms, a university timetable monitor page 1184-1308 ms. The previous asset stays that long; the web asset is on screen for its duration minus the load time (13.8 s of 15 s for the timetable page).
- The timetable page paints after its load event: black 0.3-0.8 s, blank to about 1.4-1.9 s, header, full table about 2.7 s after load. The swap waits for `load`, not for the first paint.

## Hardware decode and 4K60 (measured 2026-12-05)
Method: `tools/decode-bench`; the GPU profile was changed on the device for the test only (bind-mounted `gpu.py`, removed afterwards). Raw decode: `v4l2-ctl --stream-out-mmap` on `bcm2835-codec`, 360 frames, nothing else running.
- Gate: Chromium uses a V4L2 decoder only with the feature `AcceleratedVideoDecoder` (`AcceleratedVideoDecodeLinuxGL` and `...ZeroCopyGL` alone change nothing; the GPU process then opens no `/dev/video*`). The current arm64 `libcef.so` already contains the V4L2 H.264 and HEVC code: no rebuild is needed for HEVC.
- Pi 4, H.264 through the viewer with the feature on (`/dev/video10` open): 720p30 18.5 fps (0/274 dropped), 1080p30 12.8 fps (22/320 dropped, 1.2 cores): slower than software (30 fps, 0 dropped, 1.6 cores). The hardware is not the limit: raw 720p30 clip 122 fps, 1080p30 clip 56 fps. The stall of 2026-10-18 is now a slow path, not a hang. The `pi` profile stays without the feature.
- Pi 3, raw `bcm2835-codec`: 720p30 clip 62 fps, 1080p30 clip 28 fps (below real time). Not measured through the viewer (the Pi 3 viewer runs with `disable-gpu`).
- Pi 5, HEVC with the feature on: `canPlayType` answers `probably`, `powerEfficient` true (`rpi-hevc-dec` is listed), playback fails with `DECODER_ERROR_NOT_SUPPORTED` (`VideoDecoderPipeline` Initialize status 100). `rpi-hevc-dec` offers only the column formats `Nc12`/`NC12` and `Nc30`/`NC30` (128-byte columns) on its capture queue; `Fourcc::FromV4L2PixFmt` does not know them, so there is no output candidate. HEVC needs a Chromium patch (column format import or conversion to NV12); a CEF rebuild alone does not change it.
- Pi 4 HEVC (`rpi-hevc-dec`, same node type): not measured.
- 4K60: a Pi 4 needs `hdmi_enable_4kp60=1` (set in `[pi4]` since 2026-12-05); without it `wlr-randr --custom-mode 3840x2160@60` fails and 3840x2160@30 works. A Pi 5 accepts 3840x2160@60 with no option. A Pi 3 refuses every mode above 1080p: `vc4-drm: The core clock cannot reach frequencies high enough to support 4k @ 60Hz` (its EDID modes are filtered by the kernel).
- Forcing a 4K sink: copy a 4K EDID into `/sys/kernel/debug/dri/N/HDMI-A-1/edid_override`, write `on-digital` to the connector's `status`, restart `unitotem-compositor` (a running compositor does not rescan). Reset: write `reset` (not `echo reset` with a newline) to `edid_override`. Writing `detect` to `status` clears the cmdline force: write `on-digital` again.
- Software decode at 3840x2160@60 (12 s, cores net of idle), Pi 5: 720p30 0.34, 1080p30 0.70, 1080p60 54 fps 245/722 dropped 1.45, 2160p30 24 fps 91/360 dropped 3.5, VP9 1080p30 0.87, AV1 1080p30 0.86 (all 0 dropped except those named). Pi 4: every clip drops 33-39 % (about 21 fps, 1080p30 2.4 cores, 2160p30 9 fps, 3.8 cores): the compositor at 4K60 leaves no margin on a Pi 4. A Pi 4 at 1080p: see the table above.

## Transcoding speed (measured 2026-12-05)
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

## Upload check (2026-12-05)
- The rules come from `manager/utils/system/media_limits.py` (board class from the device tree, output size from the screens): per codec the (pixels, fps) combinations measured without dropped frames; `fail` lists codecs that do not play (`hevc` on a Pi). A combination outside `ok` is reported as "may drop frames", never as a measurement. Reply of `Scheduler/media_limits`: `board`, `fail`, `ok`, `recommended`.
- Header readers in the browser, measured on 16 files (MP4 with `moov` at the end and at the start, HEVC, VP9, AV1, MKV, 4K, MPEG-TS MPEG-2, AVI H.264/Xvid/MJPEG, WMV2/MSMPEG4v3, MOV MPEG-4, truncated, random bytes): Mediabunny reads MP4/MOV/WebM/MKV in 1-12 ms and 0.3-1 MB of an MP4 (4-5 MB of a WebM); it refuses AVI, WMV and MPEG-2 in TS and names no codec for MPEG-4 Part 2 in MOV. MediaInfo (2.6 MB WebAssembly) reads all of them; unrestricted it reads the whole of an H.264, VP9 or MKV file, so its read callback answers empty outside the first and last 2 MiB (same fields, 2.4 MB read of a 37 MB file). Truncated or random files read as nothing and upload without a dialog.
- Checked in the page on a Pi 5 (HEVC: dialog with "HEVC does not play on this device" and "Better: H.264, 1920x1080, 30 fps"; H.264 1080p30 and 2160p30, Xvid AVI: no dialog; two files at once: one dialog for the one that fails).

## Web page load failure and keyboard (CEF viewer)
- A document that fails to load (`Network.loadingFailed`, type Document: refused, reset, DNS) is retried by `webretry.py`: 1 s doubling to 30 s, per window and URL. It stops when the document loads (`Network.loadingFinished`, which also resolves `viewer.load.<window>`) or when the pane no longer shows that URL (`retryWebPage` returns false). The page's `online` event (binding `utOnline`) retries at once and restarts the backoff.
- Chromium does not retry a failed iframe (0 events in 60 s) and the iframe `load` event also fires for its error page; nothing readable from the frame tells the two apart (`contentDocument` null, `location` throws). HTTP 4xx and 5xx are not retried; a failed redirect target no longer matches the pane's `src`. Measured on a Pi 4: attempts at 0, 1, 3, 7, 15, 31 and 61 s.
- The keyboard hides after 60 s without a key press, a touch on its panel or a change of the focused field (`keyboard-idle.js`); the toggle stays.
- Removing the iframe (one CEF window per pane) would make the failure a main-frame event, but needs the screensaver shield, keyboard, ticker, boot, image and video layers as separate windows or layers, zoom back to the CEF zoom level, and new focus and touch routing; not done. The native viewer has one `WebEngineView` per pane.
- `ReloadPage {window_id, pane}`: reloads the web page of one pane (same URL, retry backoff reset, old frame kept until the new page paints). Sent by `Scheduler/reload_pages` to every pane that plays the playlist, only while its current asset is a web page. The playlist position stays and the asset's duration starts over (`AssetsManager.restart_current`). Calls within 1 s of the previous one for a playlist are ignored. A viewer that does not know the command ignores it.

