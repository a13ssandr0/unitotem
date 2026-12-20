# Changelog

## Unreleased

### unitotem-system (since 2022-11-01)

#### System
- Deploy: `remote-deploy.sh deploy` needs no root and no sudo; the image is split by `image-slice.py` into sparse per-partition files in tmpfs (no loop device, no mount; labels with `blkid -p`, boot FAT with `mtools`); `write-sd.sh` and `make-preboot-image.sh` read the image the same way. Measured on the dev16 amd64 image: open 9-11 s; a Windows-started deploy to a legacy-BIOS PC took about 4 minutes.
- Windows installer: every run removes the earlier `UniTotem OTA` boot entries (BIOS and UEFI) before it creates one; files already at the target are kept when identical and overwritten otherwise.
- Windows installer: server default payload is `deploy/amd64/unitotem-windows-installer.zip`; sizes refreshed for the 73.9 MB recovery initrd (new partition 256 MiB); QEMU/SeaBIOS rehearsal of the whole BIOS chain with the payload, per-PC key and a Windows-like MBR disk (`tools/release/test_win_chain_bios.sh`, 5 checks).
- Web UI: the app bar shows the progress bar down to 600 px; only below that a ring, next to the toolbar icons.
- Screens: monitor brightness per output (DDC/CI VCP 10 or `/sys/class/backlight`), percent slider in Monitor control, coalesced writes, wanted value stored, backed up and re-applied after wake and start.
- Debs: `unitotem-viewer` ships the keyboard layouts and depends on the PDF stack (PyGObject, cairo, Poppler); the own PySide6 is put first on `sys.path` for the native viewer.
- Image: stage 1 installs the PDF stack; `verify-image.sh` checks it, the keyboard data, the native viewer and the own Qt.
- Qt build: `unitotem-qt6` and `python3-unitotem-pyside6` 6.12.1-1~unitotem3 with the Qt Multimedia zero-copy patches (amd64 and arm64).
- Web UI: Enabled switch on the window's ticker card (applies at once); files dropped from the desktop upload like the Upload button; drag a file or a selection from Files into the playlist at the drop position (mouse and touch).
- API: `Scheduler/add_file_assets` takes `position`; `AssetsManager.insert` keeps the current asset. Tools: `ui-files-dnd.py`, `ui-ticker-enable.py`.
- Viewer (native): Pi 5 scene (web page, 9:16 image pane, one-lane ticker with clock and keyboard slot) installed and kept through a reboot, 0.08 cores; docs: 9:16 pane ratio beside a ticker bar.
- Web UI: Terminal and Screen windows fit the visible area on phones, follow the soft keyboard, and the Terminal no longer raises the keyboard at open (keyboard button and extra-keys row on touch); Screen no longer stays on Connecting when noVNC loads slowly. Tool: `ui-mobile.py`.
- Viewer (native): the keyboard toggle icon is drawn with equal stroke and equal margins on every side (`KeyboardIcon.qml`) instead of a font glyph.
- Tools: `vmcompare-ssim.py` keeps pixels as uint8 and computes the SSIM in bands of 96 rows (80 MB peak on a 1080p pair), same results.
- Viewer: native against CEF comparison on identical VMs (static scenes at or above 0.998, Welcome 0.995 phase-matched, ticker 0.94-0.996, PDF text 0.945-0.988); docs: comparison results and VM test notes.
- Web UI: the scheduler Reload button reloads the web page on screen (`Scheduler/reload_pages`, viewer command `ReloadPage`) and restarts the asset's duration; it no longer re-requests data and is disabled without a web page.
- Tools: `capture-keep-open.py` opens the capture card by its `/dev/v4l/by-id` name and refuses a device whose V4L2 name is not a capture card (a webcam had taken `/dev/video0`).
- Web UI: the playing row of the scheduler marks itself with inset bars instead of 4 px borders, so its content no longer sits 4 px further in than the other rows.
- Viewer (native): Identify label in Noto Sans Bold; keyboard button hidden on idle and boot pages; PDF cover centred at the fractional offset; form controls of web pages in the sans font.
- Viewer (native): text below 24 px drawn as hinted glyphs at a whole pixel size (FreeType v35), stems on the pixel grid, origin and glyph positions independent of the layout; zero-copy video limited to the VC4 (solid red on a V3D Pi 4); `perf.py` frame counter for measurements.
- Viewer (native): an asset replaces the one on screen only when its first frame is drawn (all kinds; web pages by paint timing): no black or white flash between pages or after images; a same-address Show reloads; a web Show before the profile exists waits instead of crashing. Test `test_native_swap.py`.
- Viewer (native): retry, keyboard slot, 60 s hide, NetworkManager events and touch verified on a Pi 5; native logs of retry, keyboard and PDF go through loguru.
- Qt build: qtwebengine patch, Standard font from the SansSerif hint (`unitotem-qt6` 6.12.1-1~unitotem4); the control-font user script is removed from `WebView.qml`.
- Web UI: login and setup cards fit 320 px phones; scheduler playlist tab and toolbar, Add URL dialog, remote address row and network list chips fixed on phones; settings cards have equal gutters; touch targets at least 40 px and text at least 12 px on touch screens; touch reorder of playlist rows works (handle always shown, `force-fallback`).
- Tools: `gen-api-types.py` runs without root files; `ui-reorder.py` honours credentials.
- Viewer (native): H.264 zero copy on the Pi 4 (ES context, external-texture patch 0003: no red picture, full-range streams correct): 1080p30 from 0.79 to 0.29 cores; zero copy only with an ES context.
- Viewer (native): one web profile shared by all windows (a second output no longer crashes the manager); every window goes to its own output; startup no longer hangs with two outputs.
- Viewer (native): orderly shutdown (windows, shared web profile, application) fixes the SIGSEGV at stop and restart; `STOPPING=1`; a stop during window creation is applied at once; verified with 25 cycles on a Pi 4 and 30 on an amd64 PC.
- Benchmark: Settings, Benchmark: job, API, native runner, reference table of Pi 3/4/5 and PC, JSON report, `unitotem-bench-data` clips.
- Manager: opt-in usage statistics (first-setup choice, Settings, weekly anonymous report, error signatures, benchmark numbers, `unitotem-telemetry --show`, backup part); reference receiver `tools/telemetry-server` with k-anonymity.
- Screens: `reset_output` on an output without a preferred mode goes to its first listed mode.
- Image: native viewer with own Qt 6.12 (`unitotem5`) and the PDF stack, plymouth theme skips `update-initramfs` on A/B; build 2026.12~dev14 verified (321 amd64, 295 arm64 checks, amd64 booted in a VM); package locks renewed (PDF stack, security updates).
- Ticker: sources, window bar and failing-source notification follow the playlist permission (`scheduler`); area and pane tree stay administrator-only.
- CEF removed: cefpython, `vendor/cefpython`, the CEF viewer, its page, routes and CEF build tooling and docs, `viewer_backend`, the Debian PySide6 and `qt6-wayland` dependencies, pdf.js and simple-keyboard; `user_agent()` is a constant Chrome/140 string; the image no longer purges `libclang1-19` and `verify-image` checks that CEF and Debian PySide6 are absent (about 360 MB installed less, estimate).
- Web UI: pdf.js, simple-keyboard and the viewer-page entries removed; the manager no longer serves the idle and PDF pages.
- Native viewer: A/V sync measured: the player aligns beep and flash to 0.04 ms across codecs and containers (video leads the audio clock by one frame, no drift over 62 s); about 97 ms audio latency end to end on HDMI.
- Viewer (native): format matrix on Pi 3, Pi 4, Pi 5 and amd64 (86 media files, 34 images; `docs/manager/format-matrix.md`): every video codec plays, HEVC in hardware on a Pi 4 and Pi 5; upload check rules from the matrix (`media_limits.py`, no codec refused); tools `decode-bench/make-matrix.sh` and `make-images.sh`.
- Image 2026.12~dev15 (CEF removed) built, verified (326 and 300 checks) and shipped to the test devices: ROOT_A smaller by 390 MiB (amd64) and 529 MiB (arm64); `verify-image` checks `apt-get check` and `dpkg --audit` correctly for a foreign-architecture image.
- Image 2026.12~dev16: apt works on the amd64 image (DKMS, kernel headers and compilers purged with apt, NVIDIA modules in `unitotem-nvidia-modules`; -284 MiB installed, xz 1320 MiB); `verify-image` proves `apt-get check` and an install with a local index on both architectures.
- System: the Pi firmware extras moved from `/etc/unitotem/config-extra.txt` to `/usr/share/unitotem/config-extra.txt` (image-owned); the update drops a legacy copy. Shipped to the test devices.
- Viewer: the web profile is a disk profile (it was off-the-record and kept nothing) and persists across A/B updates (`browser-qt` in `unitotem-persist-paths`, checked by `verify-image`).
- Manager: first access converges from any state: `/setup` adopts an existing non-system account (password policy checked first, groups `sudo` and `users`, login shell, idempotent; an interrupted run is completed by the next); a device updated from a version with another account model is no longer locked out.
- Rule: development-time bugs are fixed with idempotent, state-robust phases, with no migration code for development-era states (CLAUDE.md).
- Viewer: the native Qt viewer is the default (`viewer_backend` defaults to `native`; `cef` still selects the CEF viewer).
- Viewer (CEF): a web page that fails to load is retried (1 s doubling to 30 s, at once on `online`); the keyboard hides after 60 s without input; the keyboard button docks into the ticker bar when it would cover it.
- Viewer (native): web view retries HTTP 5xx/408/429 (1-30 s, Retry-After honoured), other 4xx (60/120/300 s) and blank pages, with +-15 % jitter on every delay.
- Viewer (native): the keyboard button becomes a 56 px slot of the ticker bar when it would overlap it; the keyboard hides after 60 s without input; a failed web page load retries with 1-30 s backoff and at once when NetworkManager reports the network back.
- Viewer (native): entry point wired to the manager (stage, panes, protocol, PDF and upload paths, Wi-Fi on Welcome, first-frame gate for the boot splash, null background keeps the automatic colour); on-screen keyboard drawn natively; Pi 5 through the manager protocol: image 0.00 cores, 720p30 software video 0.27.
- Viewer (native): stage, panes, split layout, screensaver shield, touch-setup veil and QtWebEngine web view (Pi 5: 60 fps single pane, 0.36 cores); idle scenes (boot, Welcome, No Assets, Identify) and vector text (SSIM 0.988-0.999); ImageView/VideoView/AudioView (image SSIM >= 0.9993 on a Pi 4); PDF view with an on-disk WebP page cache and in-process Poppler; ticker and clock port of `ticker-core.js` (SSIM 0.983-0.990, Pi 5 60 fps at 0.03-0.1 cores).
- Qt build: zero-copy DRM_PRIME video patches for Qt Multimedia (`tools/qt-build/patches`, applied by `build-qt.sh`): Pi 3 H.264 1080p30 at about 0.25 cores instead of 1.0.
- Viewer (native): fix of the `VectorText` item size (bounds were scaled by the pixel size instead of size/256, items 16x too tall).
- Image: own Qt 6.12 packages (trimmed, 314 MB amd64 / 302 MB arm64 installed) in the stage-1 set, `verify-image.sh` checks, licence notices (SBOMs, Chromium credits); `unitotem-viewer` depends on them.
- Tools: `tools/vm-compare/scenes` (QML No Assets scene, offscreen renderer, vector-text experiment); docs: text fidelity of Qt against the CEF page (SSIM 0.9945 with vector text).
- Docs: identical-VM comparison test bed built and calibrated (static scenes bit-exact, Welcome animation phase-matched).
- Tools: `tools/vm-compare` (SSIM screenshot comparison, noise calibration, tests); docs: telemetry design note, PDF page cache sizes.
- Docs: Qt 6.12.1 and QtWebEngine 6.140 (Chromium 140) tested from the PySide6 wheels on a Pi 3, Pi 4 and Pi 5; Pi 3 video works with an ES 2.0 context; decisions of 2026-12-06.
- Docs: Pi 3 video cause (no `texture_rg` on VC4) and tests with Qt and mpv; QtWebEngine and Chromium versions; yt-dlp assessment; PDF page cache design (native viewer).
- Docs: native viewer Phase 0 measured on a Pi 3, Pi 4 and Pi 5 (QtMultimedia video, FFmpeg decode matrix, Qt Quick graphics, QtWebEngine in one scene, PDF render time).
- Docs: transcoding speed of `ffmpeg` (software and V4L2 hardware H.264) measured on a Pi 3, Pi 4 and Pi 5.
- Docs: hardware decode and 4K60 limits measured on a Pi 3, Pi 4 and Pi 5 (`AcceleratedVideoDecoder` gate, HEVC blocked by the column pixel formats, Pi 3 refuses 4K).
- Raspberry Pi 4: `hdmi_enable_4kp60=1` in `[pi4]` of `config.txt` and `config-extra.txt` (always on).

#### Manager
- Cleanup: dead code removed (unused logging importer, netplan module, stub helpers, placeholder web UI page, unused CSS and imports); no behaviour change.
- Remote control: the discovery list also shows a paired client that is offline and announces as unpaired ("Paired, offline"), with a "Re-pair" action; re-pairing keeps the peer's enabled flag and pairing date, and a failed re-pair keeps the old peer.
- Web UI: in the Files card a click on a file opens its preview; selection is the checkbox only.
- Default playlist: named after the hostname and following it until renamed by hand (`name_manual`).
- Pairing: the administrator compares the certificate fingerprint of a client or server as 7 words (EFF large wordlist, about 90 bits, CC BY 3.0) instead of a hexadecimal string; the API adds `fingerprint_words` next to every `fingerprint`, and the full SHA-256 is still pinned and compared.
- Web UI: the Files card lists each playlist once per file (a playlist using a file in two assets showed its name twice).
- Screens: brightness on hybrid laptops: an ACPI video backlight that names a GPU (not a connector) is assigned to the only internal panel (eDP, LVDS, DSI) of that GPU; before, two such devices left the panel without a brightness control.
- Native viewer: a paired client starts its local viewer at boot; the viewer start depended on the pairing (a term written for the retired CEF viewer), so a client that rebooted while paired stayed on the boot splash for ever.
- Web UI: Info page card "Video decoding": hardware decoders (codecs) of every DRM render node from libva (ctypes, cached), each with an `Active` or `Off` chip for the GPU's power state before the probe; new Display API method `video_decoders`; the Graphics card is unchanged.
- Native viewer: on a PC with several render nodes the manager tells Qt Multimedia which kernel driver drives the screen (`UNITOTEM_VAAPI_KERNEL_DRIVER`, sysfs only), and the Qt build (patch 0004, `unitotem-qt6` and `python3-unitotem-pyside6` 6.12.1-1~unitotem6) opens the VA-API node of that GPU instead of the first one; a hybrid laptop with a dead second GPU showed a black screen during video because FFmpeg took the first render node.
- Native viewer: the No Assets scene appears at once; `IdleView` emitted `loaded` before the pane could receive it, so the pane waited for its 10 s reveal timeout (measured 10.04-10.25 s on two amd64 PCs through the screen-view VNC, 0.18-0.7 s with the retired viewer).
- Web UI: public `/favicon.ico` (the icon restored from history, `webui/public/`); a path that names a file is a 404 before the session check instead of a redirect to the login.
- Updates: the notification of a finished slot copy reads `Slot A copied to slot B successfully`, with no text.
- Boot: the viewer no longer shows the ring alone for a moment before the wordmark: the boot page reports its first frame only after its web font is loaded (and preloads it).
- Editing the fit, background, zoom, pinch setting or address of the asset on screen shows it again at once (it waited for the next showing); test `test_asset_view_refresh.py`.
- Tools: `tools/qt-build` builds Qt 6.12.1, QtWebEngine 6.140 (Chromium 140, proprietary codecs) and PySide6 6.12.1 as `unitotem-qt6` and `python3-unitotem-pyside6` under `/usr/lib/unitotem-qt` (amd64 and arm64 cross build done; measured on a Pi 3 and Pi 4).
- Upload check: the web UI reads a video's header before uploading (Mediabunny, MediaInfo WebAssembly for AVI/WMV/TS) and warns when the board may drop frames or cannot play it, with a better format; `Scheduler/media_limits` carries the rules per board.
- The viewer's video element sets `disableremoteplayback`: Chromium overlaid its cast button on a playing video (seen on a Pi 3).
- Network page: a wired interface is configured from its row (Automatic or Manual: address, prefix, gateway, DNS) with a profile of its own (`Wired end0`), the image's default profile shows as "Automatic (default)" and cannot be edited or deleted, and the lists follow NetworkManager by themselves (a watcher on its D-Bus signals pushes devices, connections and active connections, whoever changes them).
- Updates page: the comparison of two versions follows dpkg and the updater (`utils/version.js`): `2026.12~dev10` is newer than `2026.12~dev9` (the page compared the text, offered "Install and restart" towards the older slot and showed the warning on the wrong one).
- Updates page: slots, firmware and EEPROM in one card (a "Raspberry Pi" group under the slots, "Update firmware" inside it) with one "Check updates" button that looks for a new system and for newer firmware and EEPROM in the archive; the rows are two lines on narrow screens.
- The Raspberry Pi card compares with the running system by itself (one check per start of the manager when none is cached) and has one button, "Check updates", which looks in the Raspberry Pi archive; the system source no longer offers the package over a newer firmware set left by an online update.
- Web UI: one Material Design linear progress indicator (thin rounded track, label and percentage outside the bar); the running operation or upload shows in the app bar (a ring below 1280 px) and no longer as a pop-up or a bell entry; the Updates page warns, in a Markdown-style call-out, when the running slot is older than the other one (kept while an operation runs); the notification icons have no extra space; the theme (light / automatic / dark), Restart, Suspend and Power off moved into the user menu above Logout.
- The bar and the Updates page of an uploaded bundle are titled "Installing the update file" for the whole run (the manager carries the flag in `Settings/Update/status`).
- An uploaded update refused at once (not newer, damaged bundle, wrong architecture) is told as `update.failed` with the updater's text: the watcher now waits for the result of a run the manager started instead of only reporting runs it saw in progress.
- Updates page: the button "Upload" next to "Check updates" sends one signed update bundle (`POST /update/upload`, raw body streamed to the updater's upload folder, at most 4 GiB, free space checked first, one at a time) and the updater installs it with `install-bundle`; the Raspberry Pi card's "Check" compares with the running system and "Check online" with the Raspberry Pi archive (`Settings/Firmware/check(source)`), the offered update is tagged System or Online.
- The action buttons of the Updates and Raspberry Pi cards wrap on narrow screens ("Download" was cut off at 375 px).
- The "Reconnecting..." overlay shows only after 2 s without a connection and the socket retries after 0.5 s, doubling up to 3 s (a browser network change dropped the websocket and flashed the overlay for a moment).
- Updates page: each slot is two lines on narrow screens (version and chips on one line; below 600 px the action is an icon); the Raspberry Pi card (was Firmware) has a row "Firmware" showing the installed, `Custom` or `Custom (from <version>)` firmware; the EEPROM chip reads "Restart pending"; `Settings/Firmware/apply` takes `restart` and the manager restarts the device itself after the update ("Update and restart?").
- The Qt boot splash draws the same logo and the slot/version line as Plymouth and "Starting viewer" under it (`bootsplash.py`, `splash.py`).
- Restoring the `uploads` backup part replaces files by name (`UploadManager.restore`, temp file then rename), creates no assets and no `_2` copies, refuses unsafe names, more than 10000 files and a size that does not fit the free space; the file list refreshes at once.
- A screen or pane with no playlist assigned plays the default playlist (it stayed on the "no assets" page after a restore or on a new node); the default, a deleted playlist, an unassigned pane and a restore re-sync every window at once without a restart; the playlists backup carries the screen assignments by screen name (`assignments`, version 1; the local viewer only, never overriding an existing assignment); the layout select says "Default playlist" for no explicit assignment.
- Slot copies are shown on the Updates page with a progress bar (phase, percent, size), correct after a reload and for operations the node started itself, other controls disabled while it runs; the notification `update.progress` is persistent at the highest level (`error`), updated in place, not dismissible while running and replaced by a result; no more 2 s status poll.
- Viewer: switching from an image to a web asset showed the previous web page, then black, then the new page; the new page now loads out of sight (10 s limit) and replaces the previous asset when loaded (`boot-screen.html`, `tools/viewer-swap-test.py`).
- One date-based version for the image and the manager packages (`YYYY.MM`, `YYYY.MM.N`, `YYYY.MM~devN`); the manager reads `/usr/share/unitotem/unitotem-release` at runtime (`manager/utils/release.py`) instead of a hard-coded `3.0.0`, so the login, setup, scheduler, viewer idle pages, web UI, `--version` and `/health` show the full version. `tools/set-release-version.sh` bumps `debian/changelog`.
- A playlist loaded at start was never bound to the clients' push: an edit (duration, name, enable) changed the playlist but the page kept the old value until a reload. `PlaylistsManager.set_binder` binds every playlist, loaded, created or restored.

#### Image and build
- Build: stage 1 is split into a base (apt packages under the lock, `stage1-base.tar.gz`) and a local layer (`stage1-local.sh`: OTA payload and the locally built debs, final lock verify), so a change to a local deb or the OTA engine no longer reruns the package stage; stage staleness is decided by input content hashes (`unitotem/stamps.sh`, stamp files) instead of file times; `FORCE_STAGE` accepts `0 1 1l 1b 2`; `XZ_LEVEL` sets the stage 3 compression for development builds; per-stage timings in the log. Test `tools/release/test_build_stamps.sh` (68 checks).
- `tools/decode-bench`: plays clips of several codecs through the real viewer of a board and reports what Chromium can decode, the dropped frames and the CPU load (no root login, the manager API and ssh as the administrator).
- Offline update: `unitotem-release bundle` packs a signed release into one `.update` tar; `unitotem-update install-bundle FILE` verifies it like an online fetch (keys, manifest signature, sha256, `not-newer`) and writes the other slot, then deletes the file; `status` reports `upload_dir`; new codes `bad-bundle`, `bundle-path`, `arch-mismatch` (a release for another architecture is refused, online too); uploads older than a day are removed at the start of fetch, install-bundle and repair.
- Raspberry Pi firmware and EEPROM are checked against the running system's own packages, offline, by default (`unitotem-firmware check --source system`); the Raspberry Pi archive is an explicit second source (`--source archive`); `status` and `check` report the `source`; `apply` stages from the cached check's source and refuses with `no-check` when none is cached.
- Firmware files version: the arm64 image and the preboot card record the firmware they carry in `unitotem-firmware.json` on the FAT (`raspi-firmware` version from dpkg, sha256 of bootcode/start/fixup; `make-boot-tree.sh`, `verify-image.sh`); `unitotem-firmware status` reports the recorded set, else the package version, else `files.custom` with `files.package`.
- EEPROM: `eeprom.pending` needs `pieeprom.upd`, `recovery.bin` and a staged build newer than the installed one; the new `unitotem-firmware cleanup` removes the leftovers of a flashed update and runs from the boot helper (the chip stayed after the restart).
- `rpi-eeprom-update.service` drop-in: `ExecStartPost` remounts the boot FAT read-only after a successful run (the oneshot stays active, so `ExecStopPost` never ran and the FAT stayed read-write).
- GRUB boot pictures for any display mode: after a confirmed boot `unitotem-update` records the mode and, when the picture for it is missing, starts a detached unit (`unitotem-boot-pictures`, 90 s limit, op lock, never inside boot-ok) that generates the ESP logo and the running slot's text picture from the image-owned kit `/usr/share/unitotem/grub-boot-tool`; the preferred display is an eDP panel, else the first connected; the deploy probe prints the mode and `set-trial-boot --gfx` records it before the first boot.
- Boot hand-over measured on the amd64 test PC (HDMI capture): the burst of console text at the Plymouth hand-over was Debian's `plymouth-quit.service` ending Plymouth before the compositor; `unitotem-compositor.service` now replaces it as gdm3 and lightdm do (`Conflicts=plymouth-quit.service plymouth-quit-wait.service`, `OnFailure=plymouth-quit.service`) and quits Plymouth with `--retain-splash`; `verify-image` checks it.
- The compositor's own mouse pointer (drawn from labwc's start until a client sets a cursor; no pointing device exists) is hidden natively: `labwc-rc.xml` binds `W-F23` and every window rule to `HideCursor` and `WarpCursor`, and `labwc-autostart` presses the key with `wtype` once an output exists; measured on a production Pi 3 (cursor plane) and on the amd64 test PC (HDMI capture); `verify-image` checks it.
- amd64 images carry labwc 0.8.4 (`labwc 0.8.4-1~unitotem1`, rebuilt from Debian's source package with the upstream tarball by `tools/build-debs.sh labwc`) because Debian 13's 0.8.3 has no `HideCursor`; stage 1 requires the package, `verify-image` checks the version; listed in THIRD-PARTY.md.
- Tracked tests, fixtures, docs and TODO carry no data of our own test and production systems (documentation addresses, neutral SSID and password fixtures, generic device names); device items live in the untracked local notes.
- Boot continuity (amd64 GRUB): in hidden mode GRUB draws the centred UniTotem logo as soon as the configuration starts and, when the chosen slot starts, "Booting slot X: UniTotem <version>" under it (pictures generated at build time for 17 display modes; `unitotem-update` records the display mode in `grubenv` `unitotem_gfx`); `gfxpayload=keep` and `vt.global_cursor_default=0` on the slot entries; the OTA fallback entry has neither `quiet` nor `splash`; `unitotem-grub-level` 6.
- Plymouth shows "Slot X: UniTotem <version>" from the first frame (initramfs `unitotem-splash-label` reads the slot from the kernel line and the version baked from the `unitotem` package), the name of the systemd unit being started on a second line, and "Starting compositor" on the last frame it keeps; text drawn by `plymouth-label` (freetype plugin, subset Noto Sans, about +0.6 MB in the amd64 initramfs). The compositor unit no longer clears tty1 or zero-fills `/dev/fb0`.
- The initramfs hook finds the plymouth plugin directory with `plymouth --get-splash-plugin-path` (it used `dpkg-architecture`, absent from the arm64 rootfs: the Pi initramfs had no label plugin); stage 2 refreshes the hook before `update-initramfs`; test in `test_ota_initrd_list.sh`.
- Every copy into the other root (release fetch, manual and automatic repair, first-boot clone of ROOT_B) publishes a monotonic percent with bytes, total and ETA, and a `cause` on repairs (`unitotem-update`); a tick every 10 min after boot starts the first-boot or unprepared clone when the boot-time path did not, also with the update policy off.
- Login summary (MOTD) on interactive ssh/console logins through `update-motd.d` and `pam_motd` (`unitotem-motd`: version, slot, updates, uptime, load, memory, data disk, network, screen, warnings); sshd `UsePAM yes`; Debian's `10-uname` and `/etc/motd` licence text off. `tools/release/test_sshd_pam.sh` (Docker) proves the first-access window, closed root, administrators and the MOTD rule with and without PAM.
- `verify-image`: the NVIDIA check follows the 620 branch; the exact version is the one in the package lock.
- Version scheme: `RELEASE_VERSION` is taken from (and must equal) the installed `unitotem` package; the image carries `/usr/share/unitotem/unitotem-release` (os-release format); stage 1 checks that all unitotem packages share one version; `verify-image` checks both files against the package. `unitotem-update` compares versions in dpkg order (`~` pre-releases); release tool, `fake-github` and tags use one module (`tools/release/version.py`, tag `v2026.12-rc1` for `2026.12~rc1`).
- NetworkManager Wi-Fi retry limit: `connection.autoconnect-retries=0` was rejected as an unknown key in `conf.d` (limit stayed 4); now `[main] autoconnect-retries-default=0`, checked by `verify-image`.
- Raspberry Pi EEPROM staging (`rpi-eeprom-update.service` drop-in, arm64): runs after the network and the clock are up and after `multi-user.target`, with the boot FAT writable only for the run, skipped on under-voltage or throttling, never leaves the system `degraded`; `tools/release/test_eeprom_unit.sh`.
- amd64 fallback initrd without the GPU modules and their firmware (225 -> 83 MB on disk, limit 100 MiB checked by the build and `verify-image`): an old GRUB 2.06 failed with "out of memory" loading it on a deploy from an earlier UniTotem.
- One image file per architecture (`unitotem-<date>-<arch>.img.xz`; arm64 written as MBR at build time, amd64 GPT); the `-flash` variant and `make-flash-image.sh` are gone.
- A deploy that keeps DATA carries the local accounts into the new system (`deploy-identity.py`, `ota-engine.sh install-identity`); `migrate-etc-overlay` archives the other slot's overlays instead of deleting them.
- Serial getty skipped on a port the kernel reports without a UART (`serial-getty-real-uart.conf`): stops the restart loop and its `wtmp` writes.
- Disk writes: journald stores warnings and above only (`MaxLevelStore=warning`; DATA writes measured 3370 -> 750 KiB/min on the HP 250 G5, 717 -> 206 on a Pi 4); the manager tags its log lines with journal priorities; the browser's shader/GPU caches and metrics file and its log (errors only) live in `/var/cache/unitotem-cef` (RAM).
- Installer ISO: whole console install in whiptail with one `(y/n)`, one gauge, 640x480 screen with ASCII-art logo, boot entry "UniTotem" registered in NVRAM after a verified write, boots with Secure Boot enabled.
- `remote-deploy.sh` reads the partitions straight from the full image (`--image`, required) and streams each one to the target while it pulls it: no parts files (`make-parts.sh`, `make-parts-image.sh`, `parts-lib.sh`, `Dockerfile.parts`, `MAKE_PARTS` removed). A compressed image is expanded only in tmpfs (`/dev/shm`) and refused when it does not fit; `deploy` and `recover` run as root through sudo (variables passed explicitly, sudo-rs ignores `-E`), `--help`/`probe`/`changes`/`disarm` need none. `write-sd.sh`, `make-preboot-image.sh` and the Windows install server use the same image reader (`deploy/script/image-lib.sh`).
- Preboot card: `write-preboot.sh` builds and writes it; open access (no password, no key); the repository's engine is appended to its initrd; Raspberry Pi 3 firmware files included. `remote-deploy.sh` treats a Pi 3 / Zero 2 as trial-boot capable and writes the image's table as MBR (`image_table_dos`); a default `--image` no longer picks the preboot image or dies on an unmatched pattern. New `docs/system/states-and-access.md`.
- One command: `remote-deploy.sh deploy [USER@]HOST[:PORT]` finds a fallback by its dropbear banner (written at once) or arms the running system; `recover` is gone. The fallback login is found by itself (`ota_auth_resolve`: your keys, the open login, a password asked like ssh). Short `--help` for the four deploy scripts. The scripts read no file of the development tree (image always `--image`; recovery files from the image; `migrate-legacy.py` and `import-unitotem2.py` moved to `deploy/script/`). Test `tools/release/test_ota_auth.sh`.
- `remote-deploy.sh deploy` asks the administrator (name, password twice, copy of your ssh key) before writing anything and creates it when the new system answers; only `~/.ssh/id_ed25519` is used to arm and log in (the per-target key is gone; a missing key is created without a passphrase); the fallback login accepts a root password too and asks the login when none was given. `migrate-legacy.py` without `--archive` only creates the administrator; without `--admin-password-file` it asks the password on the terminal (twice).
- `remote-deploy.sh deploy --admin NAME [--admin-password-file FILE] [--copy-key]` answers the administrator questions from the command line.
- Fallback screen: the recovery initrd carries the terminfo entries (Debian 13 keeps them in `/usr/share/terminfo`, the hook looked in `/lib/terminfo`), so whiptail gets its colours and box-drawing; `verify-image.sh` checks it.
- Fallback screen: the hand-drawn frame is gone (`ota_frame`, frame blobs, `tools/gen-frame.py`); whiptail draws its own; the logo is rendered at build time from the transparent wordmark (`unitotem/logo/gen-logo.py`, blobs no longer committed) and drawn run by run, so only the lettering is written and the background is untouched.
- `ONLY_RECOVERY=1` rebuilds only the recovery kernel and initrd (stage 1b refreshes the hook too).
- Fallback progress screen starts before the network and follows its phases (device, cable, DHCP/static/Wi-Fi, retries) in the phase line and the gauge; the address appears in the header when known; the separate splash is gone.
- Image expansion in tmpfs: `dd iflag=fullblock` (a pipe gives short reads; without it `conv=sparse` ran at ~20 MB/s): 14 GiB in 12 s instead of about 10 minutes.
- Recovery initrd built natively, with no qemu, Docker, chroot or `mkinitramfs` (`unitotem/build-recovery-initrd.py`, `NATIVE_INITRD=1`): files copied from the stage 1 rootfs, libraries by `readelf`, modules by `depmod -b`; 25 s instead of minutes; one list of names (`unitotem/files/ota-initrd.list`) read by the hook and the builder. Equivalent to the qemu-built initrd (modules, firmware, modes, `ORDER` files identical) and booted on a Raspberry Pi 3.
- Firmware card on the Updates page for Raspberry Pi 3, 4 and 5: installed `start*.elf`/`fixup*.dat`/`bootcode.bin` and, on Pi 4/5, the EEPROM bootloader; update fetched from the Raspberry Pi apt repository (InRelease signature by `gpgv`, SHA-256 of every index and package, https only, size caps), swapped file by file with `.bak` copies and rollback, refused under under-voltage, with a trial boot pending or a read-only FAT; EEPROM staged for the next reboot. Helper `unitotem-firmware` (JSON contract), manager API `Settings/Firmware/*`, `docs/system/firmware.md`.
- Firmware helper: the read-only boot FAT is remounted read-write for `apply` (it was reported as a permanent `not-writable` blocker on a real system).
- One partition table for every Raspberry Pi: the deploy writes MBR (four primaries: FIRMWARE type c, ROOT_A, ROOT_B, DATA) for all arm64 targets, the arm64 flash image is MBR, `grow_data` grows a DOS DATA primary to the disk end; amd64 stays GPT. Table choice per image and target in `docs/system/storage-and-persistence.md`.
- Deploy: `python3` is a required host tool (administrator creation, legacy migration); the terminal check no longer prints an error where there is no `/dev/tty`.
- Deploy on a real Pi 4 over an existing system (2026-11-15): MBR table written (c/83/83/83, DATA to the disk end), first boot in slot A, `admin` created and the user's ssh key installed, web login works.
- arm64 image built on the development PC without emulation (`NATIVE_BUILD=1`, default off): host dpkg/apt with `DPKG_ROOT`, 24 maintainer-script overrides (`unitotem/native/overrides`), trigger caches redone by host tools; qemu only for single target binaries (`ldconfig`, `gio-querymodules`, `gdk-pixbuf-query-loaders`, `gtk-query-immodules-3.0`). Stage 0 68 s, stage 1 3 min 20 s, stage 2 40 s, stage 3 about 2.5 min; image from nothing in about 9 minutes (qemu: about 65). `verify-image` 223 checks, 0 failed; package set equal to the lock. Design in `docs/system/build.md`.
- Every device generates its own `/etc/machine-id` on the first boot (the image ships an empty file and the D-Bus link), and `unitotem-hostname` names it `unitotem-<last three bytes>` with the same suffix as the hotspot SSID `unitotem-<SUFFIX>`; `verify-image` checks it.
- Smaller deploy image: the A/B images hold only the boot partition and ROOT_A with its ext4 shrunk to the minimum (`unitotem/shrink-root-image.sh`); ROOT_B and DATA are created by the deploy (`image_describe` synthesizes them from `unitotem-layout`) or on the first boot of a flash image, and ROOT_A grows offline to the slot size (deploy: `e2fsck` + `resize2fs` in the fallback; flash image: `grow_root` in `local-premount` before the root is mounted); the signed update payload stays a full-size slot filesystem (`unitotem-release build-ab --slot-bytes`). arm64: 3.68 GiB expanded (was 14), expansion in /dev/shm 3.2 s; amd64 5.09 GiB. Verified: arm64 `verify-image` 230/0, amd64 257/0, amd64 deploy rehearsal UEFI and BIOS, flash image first boot in QEMU.\n- Deploy output: one confirmation everywhere, `(y/n)` (y or yes in any case; `confirm` in `deploy/script/lib.sh`, `write-sd.sh`), no more `[type YES]`; the partition copy shows a `pv` bar (percent, rate, time left) on the host instead of `partclone`'s line per second (`partclone.restore -q` on the target, its errors kept in `/run/ota-partclone.log` and printed on failure); the `Permanently added ... known hosts` line and the `tar ... time stamp in the future` warnings (the fallback has no clock) are gone (`LogLevel=ERROR`, `tar --warning=no-timestamp`; the engine ones need an initrd built from this tree).
- Installer ISO and Windows installer brought to the current image format: the ISO asks one `(y/n)` confirmation (y or yes in any case), requires `min_disk_bytes` in `payload.info` (ESP + two slots + 256 MiB, computed from `unitotem-layout`) and marks smaller disks `(too small)`; the live image writes the minimal image with `xz | dd` and verifies it by read-back, ROOT_B/DATA and the ROOT_A growth come from the first-boot initramfs code; the Windows server asks one question, prints `deploy/script/remote-deploy.sh deploy <ip> --image <abs> --yes`, Windows on ARM is refused; `tools/win-lab/recover-driver.sh` removed (parts-era, unrunnable). Tests: installer ISO 75/0 (BIOS, UEFI, two disks, Secure Boot, small disk, screenshots), Windows server 96, Pester 88.
- `deploy/script/write-iso.sh`: writes the installer ISO to a USB stick with the checks of `write-sd.sh` (whole disk, nothing mounted, not the system disk, medium present, big enough, `(y/n)`), reads the copy back and compares.
- ROOT_B is no longer written or formatted by the deploy, `write-sd.sh` or the flash image's first boot: it is a blank partition (type 83, first MiB zeroed) and the first confirmed boot clones A onto it with the existing `repair --auto` (new causes `first-boot` and `unprepared`; the verified clone is the marker, a power cut repeats it; `fetch`/`apply` answer `busy` while it runs). The preboot card and the arm64 full image start from one boot tree (`unitotem/make-boot-tree.sh`: Pi firmware, recovery kernel and initrd, recovery config; `make-preboot-image.sh --tree`), so those files are produced once and byte-identical (card: 36 of 36; full image: 34, `config.txt` and `cmdline.txt` are slot-specific). All images rebuilt (2026-11-16 names, `IMG_DATE`): arm64 full 599 MiB / 3.68 GiB expanded, arm64 flash, preboot 37 MiB, amd64 1726 MiB; `verify-image` arm64 233/0, amd64 260/0; amd64 deploy rehearsal UEFI and BIOS 4/0, first-boot layout 30/0 (ROOT_B cloned and sound).
- Boot health: the first-boot certificate starts at the epoch (it started at the time of the first boot, and a wrong RTC made it not yet valid, so the health gate failed and rebooted until the fallback); the gate pins the manager's certificate by its bytes instead of checking its dates (`test_health_pin.py`, 13 checks).
- The "No Assets" screen follows the network like the welcome screen: the address at the bottom is rewritten when the address stream (`/unitotem-first-boot/address`) reports a change (it was drawn once, so a DHCP lease that arrived later never showed).
- ACPI event storm guard (`unitotem-acpi-storm-guard` + timer): masks any ACPI event above 2000 per second until the next boot (HP 250 G5: GPE 03 at 10000 per second kept `irq/9-acpi` and `kacpid` above a CPU; masked at run time the CPU went to 99.6 % idle); `test_acpi_storm_guard.sh` 12 checks.
- Disk usage of an unmounted ext filesystem (the other root slot) is read from the superblock with the metadata overhead (`s_overhead_clusters`) removed, as `statvfs` does for a mounted one: ROOT_A and ROOT_B with the same content showed 4955/3894 MiB against 5120/4059 MiB; `test_lsblk_usage.py` (10 checks).
- An ACPI storm that the guard masks is recorded in `/var/lib/unitotem/acpi-storms` (event, first and last seen, highest rate, boots; survives reboots and updates), shown as a persistent warning per record on the Info page and raised once per event per boot as a notification (manager `acpi_storms.py`, WS `Settings/AcpiStorms/list`; guard test 30 checks, manager 1811 tests, web UI 61).
- Directory layout: `build/` for every compilation temporary (stage tarballs, apt cache, extra debs, recovery kernel and initrd), `deploy/<arch>/` for ready images only, `deploy/script/` for the deploy tooling (moved from `deploy/`); new `deploy/script/write-sd.sh` writes an image to a card or disk (partition table, partitions, `partclone` per partition, `pv` progress) with `tools/release/test_write_sd.sh`.
- Graphics profile of the first-boot welcome page on three outputs and DevTools profiling tools (`tools/ubuntu-proto/`, `docs/manager/viewer.md`).
- Ubuntu 26.04 base and NVIDIA 580/595 driver extensions evaluated under Secure Boot (`docs/system/ubuntu-gpu-evaluation.md`, `tools/ubuntu-proto/`).
- GRUB slot titles `UniTotem <version> (Slot A|B)` (version read from each slot's `grub-version`); `unitotem-boot-entry` names the firmware entry that booted the system `UniTotem` (loader entries only).
- The recovery initrd gets the current `ota-engine.sh` (stage 1b refreshes it from the repository, not the stage 1 tarball); verify-image compares the engine copy of the recovery initrd and of the slot initramfs with the repository's.
- Kiosk image on Debian 13 (trixie), amd64 and arm64, built with Docker or natively on the Pi.
- arm64 uses the Raspberry Pi kernel, raspi-firmware boot files and a slimmed initramfs.
- amd64 boots on BIOS and UEFI; Intel, AMD and NVIDIA GPUs supported, vendor picked at runtime.
- Wayland-only image (labwc); X11 session removed.
- Project renamed from kiosk to unitotem in image, build, tool and unit names.
- Image installs manager packages via apt (metapackage, node, viewer, CEF, theme); no venv or pip.
- Reproducible builds: package versions locked from a Debian snapshot; security updates renew the lock.
- Pre-build update check reports urgency from pocket and changelog.
- Local .deb overrides, parallel prefetch with aria2, persistent apt cache, pigz stage tarballs.
- Stages rebuild when the previous stage changes; interrupted builds clean leftover mounts.
- verify-image checks project rules on the finished image (AppArmor needs auditd, CEF helper exec bit).
- Chromium, compilers, haproxy and DKMS signing private key removed from the image.
- Loopback and power-cut test harnesses for the A/B update path.
- Legacy installer ISO removed (it installed a broken single-root system and asked for a root password); a new A/B installer is planned.
- Neutral defaults: locale en_US.UTF-8 and time zone UTC; SSH sessions get the locale (`/etc/profile.d/unitotem-locale.sh`, sshd `SetEnv LANG`); `btop` added to `htop`; verify-image checks them.
- README: disk size recommendations (Raspberry Pi 32 GB, PC 64 GB, minimum 16 GB); first-login text matches the sudo/users accounts.
- Smaller root: GStreamer, `tigervnc-scraping-server`, `nvidia-vaapi-driver`, Mesa Vulkan drivers, `libclang1-19`, NVIDIA CUDA/NVDEC/Vulkan libraries and (arm64) the `firmware-linux*` packages are no longer installed (root asset 639 -> 499 MB arm64, 1059 -> 913 MB amd64); verify-image checks them.
- A power cut inside the first-boot resize of DATA resumes by itself: one `e2fsck -fy`, only while the growth is pending, then the resize continues (reproduced and tested in containers: 163 checks).
- Kernel 7.2, firmware 2026, Mesa 26, PipeWire 1.6 and WirePlumber 0.5.12 from trixie-backports (pinned by file); NVIDIA 620 with the open kernel modules from NVIDIA's repository (Turing and newer); kernel module built by DKMS and signed; `nouveau` fallback unit for older GPUs, with `firmware-nvidia-graphics` shipped (Pascal verified on a GTX 1060 in a passthrough VM).
- amd64 firmware set widened (Intel, Realtek, Atheros, MediaTek, Broadcom Wi-Fi/Bluetooth, microcode); `initramfs-tools` installed before the kernel; unused Chromium flags removed.
- Image root carries the recovery set (`/usr/share/unitotem/recovery`, with a level); verify-image checks it, the NVIDIA stack and the firmware blobs.

#### A/B updates
- A/B root layout is the only layout: ROOT_A/ROOT_B slots, 6 GiB each, 16 GiB image.
- unitotem-update: status, check, fetch, apply, confirm, boot-ok, rollback, cancel, signed manifests.
- Same backend for amd64 GRUB and Raspberry Pi tryboot with os_prefix.
- Trial boot promoted only after unitotem-boot-ok; boot counter and four fallback guarantees.
- Rollback target recorded at fetch; /etc edits and local accounts carried to the new slot.
- Interrupted updates recover: durable state, slot re-verification, forensic events.log.
- Power-cut hardening: read-only FAT, emergency reboot, idle watchdog, journaled DATA with fsck.
- Automatic updates with policy: off, download, stage, reboot or scheduled; staged with backoff.
- Failed slot repair rebuilds the damaged copy from the running slot; runs after plain boot.
- ESP GRUB config follows the image, refreshed after confirmed boot, never downgraded.
- GRUB fallback list uses numeric entries; fallback waits 6 h for a host.
- Persistent on DATA: SSH host key, uploads, TLS key, browser profile, crontabs.
- Update root public key embedded in image; release tooling for keys, assembly, encrypted backup.
- An update leaves the manager and SSH responsive on an SD card: `bfq` and capped dirty pages while the image is written, `xz` on one thread, everything restored afterwards (no web timeouts in 127 probes on a Pi 4).
- After a confirmed boot the boot partition (ESP or Raspberry FIRMWARE) is refreshed with the image's recovery kernel, initrd and dtbs when its level is higher (never on a trial boot); deploy takes the recovery set from the parts set.
- `slot_sound` requires a kernel and initrd on GRUB; update lock no longer unlinked on release; health check verifies TLS against a CA file; `unitotem-maintenance` stops when `update-grub` fails.

#### Deploy and recovery
- `recover` of a node armed with a fixed address installs the system with the same address and gateway (`--net-dns` for the resolvers).
- The deploy checks that the target can open the data connection to the host and, when it cannot (a node behind a VPN), pushes the data through the OTA session into an `nc` on the target's loopback.
- A target that had a fixed wired address reaches the OTA fallback at it: the address and gateway travel on the kernel command line (a node on a routed network has no DHCP server and the earlier system leaves no boot FAT to read them from).
- Deploy through a non-root login user: the escalation message no longer lands inside the backup stream (the archive of a password-sudo target was corrupt).
- Deploy of a Raspberry Pi 4/5 whose firmware has no tryboot: the script first saves the old firmware files, upgrades `raspberrypi-bootloader`, restarts the board and probes again (refused while under-voltage is reported; `--no-firmware-update` skips).
- Deploy probe: dhcp or static is read from the default route protocol, so a stale lease file no longer turns a static node into a DHCP one.
- `remote-deploy.sh deploy` migrates the settings of a 2.x node from its own backup archive (the administrator is `USER@`, password typed; `--timezone`): first administrator, playlist assigned to the windows, media, hostname, time zone, power/reboot timers from the crontab.
- Remote deploy over SSH reflashes existing devices without physical access.
- Two-stage OTA: RAM-resident fallback restores ROOT and BOOT, DATA preserved.
- Adopts stock Raspberry Pi OS and earlier single-root UniTotem devices; network settings carried over.
- Backs up device data with verified checksum before overwrite; stops on failure.
- Pre-OTA check lists local changes the update would destroy; --accept-changes confirms digest.
- Secure Boot detected: shim, no shim or abort; signed shim and GRUB chain staged.
- Non-root SSH targets via sudo; fallback discovery on subnet; --fallback-only option.
- Minimal Raspberry Pi SD image carrying only the OTA fallback.
- Recovery keeps DATA when a read-only fsck passes.
- OTA screen: logo, phase and progress gauge, English text, adapts to any resolution.
- Fallback: DHCP on every wired interface, low-resolution GRUB entries, brcmfmac Wi-Fi modules.
- Deploy post-check probes the web interface instead of logging in as root; `OTA_AUTH=key` mode in `deploy/script/lib.sh` for hosts with an installed key (the fallback no longer has a fixed password, see below).
- `deploy/script/lib.sh`: `OTA_FALLBACK_USER`, `OTA_FALLBACK_KEY`, `OTA_FALLBACK_PASSWORD` (environment only), `OTA_FALLBACK_OPEN`; per-target keys under `~/.local/state/unitotem-deploy/`; `recover --fallback-user`; `unitotem-ota-arm --authkey-file`.
- Legacy BIOS amd64 PCs are deployed and recovered like UEFI ones (BIOS-boot partition captured and restored raw); proven in a SeaBIOS VM: deploy, first boot, update with trial, fallback, power cuts, repair, recovery entry.
- Single-root deploy branches removed (A/B only); fallback watchdog stands down only on an authenticated session; `remote-deploy.sh` `changes` exits 0/1/2/3; `make-parts.sh --out` honoured.
- No DATA partition: `/etc`, `/root` and `/var` are tmpfs overlays (state lost on reboot) instead of a read-only root; the status shows `volatile:*`.
- First boot on an MBR disk creates ROOT_B and DATA (pending types 0xda/0xdb); the Raspberry 3 boots a DOS table (`work/pi3-mbr` scripts convert a GPT card in place).
- Boot counter on the boot FAT: after 3 boots without a healthy manager the initramfs enters the OTA fallback (SSH on 2222: boot-FAT key, admin password from DATA, or open mode on a never-configured device); `unitotem-boot-ok` clears it once `/health` answers.
- First-admin script stops with one line when `/etc` is read-only and prints one line when settings are volatile.
- The fallback waits up to 30 s for a USB Ethernet adapter, gives the links 12 s and keeps retrying the network for ~35 min when it has no address (Raspberry Pi 3); `work/pi3-mbr/rewrite-sd-via-fallback.sh` rewrites a whole card remotely through the fallback (proven on a Pi 4: image, read-back hash, first boot creates ROOT_B and DATA on an MBR disk).
- `/home` is a size-capped tmpfs when there is no DATA, so the first administrator can be created.

#### Boot and display
- Secure Boot: the image's boot loader is the Debian-signed shim chain from the first boot (`EFI/BOOT`: shim as `BOOTX64.EFI`, MokManager, signed GRUB, stubs in `EFI/BOOT` and `EFI/debian`), no alternative version of the loader on the ESP; it boots with Secure Boot on or off, so nothing is activated or chosen at deploy: `--secure-boot`, `secure_boot_gate` and the engine's activation step are gone; the ISO, Windows payload and installer follow.
- Secure Boot chain (shim, signed GRUB, signed kernel) booted again under QEMU/OVMF with the Microsoft keys on build 2026.11.66, kernel locked down; the plain image is refused.
- Plymouth UniTotem theme starts before the OTA check; held until the compositor starts.
- Black gap at boot cut to about 0.5 s on Raspberry Pi 4.
- Boot orientation set per display connector on Raspberry Pi and PC.
- Display setup left to KMS; KMS on Pi 3; arm_boost on Pi 4.
- Screen-control tools in image: ddcutil, i2c-tools, cec-ctl; python3-libgpiod.
- Viewer uses CEF's own windowing; PipeWire user units and session D-Bus available from boot.
- /var is an overlay: logs, journal and package state survive reboots; apt works on device.

#### Network and security
- Last-resort wired NetworkManager profile with IPv6 link-local; firewall covers IPv6.
- Net watchdog reboots into OTA mode after sustained missing address; configurable in /etc/unitotem/net-watchdog.conf.
- Wi-Fi profiles retry without limit; roaming helper; radio power save off; performance CPU governor.
- Port 4443/tcp open for paired nodes (mutual TLS).
- VNC on demand via tigervnc; Debian wayvnc services masked.
- TLS certificate generated on first boot; no shared key, user or claim code in the image.
- journald stores INFO messages.
- Root starts without a password and with `unitotem-first-admin` as login shell (SSH, console, su): the first login creates the first administrator; afterwards root accepts SSH keys only (sshd `Match` on the marker group `unitotem-first-admin`).
- No fixed root password in the image (`ROOT_PASSWORD` removed); `/home` persists on DATA; identity merge keeps root's shell and marker membership across A/B updates; verify-image checks the first-access state.
- Password quality enforced by PAM (`pam_pwquality`, profile `unitotem-pwquality`, no dictionary) for `passwd`, `sudo passwd`, `chpasswd`; verify-image checks the profile and the package set.
- OTA fallback has no fixed password: a key armed by the deploy tool (per-target key, kernel command line or boot partition), or the administrators' accounts, passwords and root keys read from DATA; a never-configured device stays open like first access; dropbear runs with `-T 3 -j -k`.

### unitotem-manager (since 2.3.0)

#### Backend and API
- FastAPI and hypercorn with WebSocket API; permission-checked handlers; Pydantic v2 validation.
- Core runs alone on a server; plugins (node, viewer) added on nodes. The service runs as root.
- API schema exported at /api/schema with generated TypeScript declarations.
- Loopback /health readiness probe; per-component subscriptions.
- Uploads in /var/lib/unitotem; manager starts on a read-only root.
- Names, times, codes and file names validated before reaching commands or files.
- Review defects fixed: scheduled enable/disable, upload retries, ticker source removal, remote retries with backoff, network/Wi-Fi/hotspot input validation, timers, backup parts for screens and touch, terminal session limit, devtools paths, VNC cleanup on cancel, audio range, `--version`, bind failure exit status.
- Display outputs API (`Settings/Display/Outputs`: modes, set_mode with 15 s revert, confirm, reset) and screen identify.
- Test isolation: `conftest.py` redirects every import-time path; tests run on a test machine, never on the dev PC.

#### Web UI
- Vuetify interface with dark theme, remember-me login and permission-based menus.
- Floating windows with taskbar; floating preview for images, video, audio, PDF and web assets.
- Notification center per user, freedesktop-compliant, with bell, pop-ups and actions.
- Admin-only web terminal in a floating window; console opens with one-time token.
- Info page with model, uptime, CPU, RAM, temperature and GPU status.
- Snackbar for server errors; reloads itself when the manager restarts.
- Hostname, Wi-Fi, network, audio, backup/restore and updates pages.

#### Accounts and security
- Accounts are system accounts (PAM, group unitotem); users included in backup.
- Multi-user with group permissions; default admin/admin credentials removed.
- One password policy, always on, enforced by PAM and mirrored by the manager (8 bytes, 2 character classes, at most 3 repeated characters, not the user name); the opt-in switch is removed; the setup page and the user dialogs show a live checklist of the rules; refusals show the reason from the system.
- Uploads need authentication; backup restricted to administrators; debug API removed.
- Error pages show no version, OS, IP or hostname.
- First access shows welcome screen with hotspot credentials until an administrator exists.
- Login hardening: rate-limited login and user list (list can be hidden), redirect target restricted to local paths, password in request body, no traceback to clients, user list pushed to administrators only, first-access setup applies the password policy, login shows wrong-password errors.
- Admin = member of the group `sudo`, web access = group `users`; group `unitotem` removed; admins are normal accounts (adduser, home, bash), other users stay web-only (nologin).
- Root never logs in to the web; empty passwords refused.
- First administrator created by `/setup` or by the `unitotem-first-admin` script through one function under one lock; both close root's first-access state; the manager reconciles it at start-up and on `/etc/group` changes.
- Users page: the user list and the replies of add, delete and change of users work again (websocket multicast no longer fails when the message has a `users` field).

#### Playlists and scheduler
- Multiple playlists: rename, default, copy and move assets, drag-and-drop reorder and upload.
- Assets enabled by date and time schedule; per-playlist default duration, per-asset volume and zoom.
- Multi-page PDF upload with page count and per-page rotation.
- PDF pages render with pdf.js standard font data and character maps (non-embedded fonts).
- Per-window playlist assignment, keyed by output name, kept across reboot and screen off.
- Per-window audio output and language passed to pages.
- Internal timers with croniter replace the system crontab; legacy lines imported once.
- Suspend timer wakes the node through the RTC; manual suspend in Power menu.
- Screen timers with screen actions.

#### Layouts and ticker
- Window layout editor: area with margins, split panes, per-pane playlists.
- Per-window orientation and flip kept per screen, with portrait presets.
- RSS ticker: merged feeds, per-source error reporting, compositor-driven crawl.
- Ticker settings per window with live preview, presets and sources manager.
- Scheduled or idle page refresh for web pages, per window.
- Screensaver: home page after idle, playlist plays over it until touch.

#### Viewer and CEF
- Qt6 and CEF viewer replaces Electron; one window per screen, follows mode and rotation changes.
- Mouse pointer hidden from the start of every document and shown only after the first mouse movement, for 10 s (the hiding style was mounted before the document had a root and threw).
- A cookie written by a page in a frame without SameSite gets `SameSite=None; Secure` (a site keeping its language in such a cookie reloaded itself every 3.5 s).
- Wayland-only kiosk under labwc; output names follow the compositor (HDMI-A-1).
- Splash service shows the Plymouth wordmark and spinner until each window's first frame.
- Public-kiosk lockdown: no context menu, downloads, popups, printing or browser shortcuts.
- Crashed or reloaded pages restored automatically; pointer hidden unless a mouse moves.
- H.264 and AAC playback; video-decode switches chosen per GPU; Pi 4 runs at 60 fps.
- Camera and microphone granted without prompts; password manager and autofill off.
- Developer tools in the administrator's browser behind a one-time token.
- Pages that forbid framing shown via allow-framing switch.
- Lean Wayland-only CEF build with en-US locale only; browser profile kept, HTTP cache in RAM.

#### Screens and touch
- Screen power: DPMS first; DDC/CI, CEC, serial, Wake-on-LAN or GPIO line as fallback.
- Operator-off outputs stay off when the monitor reconnects.
- CEC: adapter matched to its HDMI connector (Pi 4 has two), real physical address, OSD name UniTotem, adapter choice in the UI; a TV left in standby wakes at start.
- Settings under an old X11 output name are merged into the compositor name.
- Screen turn and mirror applied by the compositor, also before the boot splash.
- Hot-plugged monitors update the viewers list live; manager runs with zero screens.
- Guided touch calibration (four quarters or five points, trial, keep).
- Touch devices mapped by libinput name; manual orientation via calibration matrix.
- Touch ignored on idle, boot and welcome pages.

#### On-screen keyboard
- On by default; opens next to the touched field, content slides up; can dock partly off screen.
- Layouts, long-press keys and symbols pages from AOSP LatinIME (Apache-2.0): 76 languages, 84 layouts, language and variant picker.
- Number row, shift, caps lock, arrow keys, digit pad, symbol pages, key variants by sliding, key preview.
- Smooth compositor-driven drag; focus watcher sees shadow roots and cross-origin frames.

#### Updates
- Updates page for A/B updates: row per slot, stateful download, install and confirm button.
- Copy button replaces the other slot with a copy of the running one.
- Live progress bar and persistent notification; daily background check.
- Automatic update policy card with mode and scheduled restart time.
- Base compositor configuration in /usr/share/unitotem so updates reach boards.

#### Remote control
- Nodes pair over mutual TLS with pinned certificates; remote websocket on 443 is loopback-only.
- Clients discovered over mDNS; adoption needs fingerprint confirmation.
- Adoption moves playlists, windows, layouts and uploaded files to the server; unpairing returns them.
- Remote page: server and client roles, client list, pairing requests, manual pairing.
- Browser VNC to a window output: admin only, view-only by default, ends on idle or window close.

#### Network
- One Wi-Fi row per network with optional lock; profiles not tied to one access point.
- Static address and DNS saved and applied correctly; ARP answered only on owning interface.
- Hotspot, Wi-Fi on/off and welcome page address follow the default route.
- Stopping the manager no longer disconnects the real Wi-Fi.
- Settings > Date and time: time zone selector and NTP switch/status through systemd-timedated (D-Bus); timers and schedules follow the zone without a restart.

#### Packaging
- Packages: unitotem-manager, unitotem-viewer, python3-cefpython3, plymouth-theme-unitotem.
- Install on Debian 13 system Python without virtualenv; PySide6-Essentials saves about 420 MB.
- python3-cefpython3 built for any architecture, including arm64 cross build.
- Lintian-clean source packages for libraries missing from Debian.
- Container build script and Vite development loop with backend proxy.
- Storage: filesystem usage read from superblocks and tracked on mount events.
