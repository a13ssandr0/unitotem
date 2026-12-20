# Web UI

Vue 3 + Vuetify single-page management UI served by the manager. Source `webui/`. Build output `manager/static/` (untracked, produced by `debian/rules`). One websocket (`/ws`) plus a few HTTP endpoints.

Paths: relative to `unitotem-manager/`

## Files
Core (`webui/src/`):
- `main.js`: app, Vuetify (theme `system`, primary `#2962FF`), router (history mode), chunk-reload guard.
- `App.vue`: root `v-app` with `router-view`.
- `routes.js`: route table. `/` and `/settings/*` nest under `base.vue`; `/login`, `/setup` are standalone.
- `base.vue`: shell of every `/` page: app bar, drawer, outlet, taskbar, terminal and VNC windows, power dialogs, reconnect overlay. Owns the websocket. The app bar holds the title (hidden below 600 px), `NavProgress`, the Terminal and Watch-the-screen buttons, the bell and the user menu; the user menu holds, from the top, the theme (an exclusive three-button group: light, automatic in the middle, dark; stored in `localStorage` `themeMode`), Restart, Suspend and Power off (each only with its `Power/*` permission, each opens its confirmation dialog), a divider and Logout.
- `api.js`: websocket client: `api` proxy, `useApiState`, `onApi`, `onOpen`, `canCall`, schema loader. `api.d.ts` is generated (`tools/gen-api-types.py`), do not edit.
- `windows.js`: registry of open floating windows (taskbar source). `notifications.js`: notification click and action handling.
- `keyboard-layouts.js`: layout ids `lang` or `lang/variant` of the keyboard settings. `keyboard/` is generated data read by the web UI and the native viewer (`tools/keyboard/aosp_layouts.py`, from AOSP LatinIME).
- `ticker-core.js`: RSS ticker logic of the settings preview; DOM-free and tested (the viewer has its port `native/ticker.py`). See [layout-and-ticker.md](layout-and-ticker.md).
- `settings.scss`: Vuetify overrides.
- `password-rules.js`: DOM-free mirror of the server password policy (`evaluate`, `failedIds`, `isValid`). Spec from `password_policy` (WS) or `window.__INITIAL_STATE__.rules`. Tested against `manager/tests/password_vectors.json`.
- `webui/vite.config.mjs`, `webui/package.json`: build, dev server, scripts. `webui/tests/ticker-core.test.mjs`, `webui/tests/password-rules.test.mjs`: node tests.

Pages (`webui/src/pages/`):

| File | Route | Content |
|---|---|---|
| `scheduler.vue` | `/` | playlist tabs, items (drag to reorder), uploaded files, Add URL and playlist settings dialogs |
| `viewers.vue` | `/viewers` | matrix of playlists x windows (checkboxes), RSS sources (admin); a window name opens `ViewerDetail` |
| `info.vue` | `/info` | CPU chart (stacked per core), memory, temperatures, fans, storage tree, Graphics card (viewer GPU features), Video decoding card (hardware decoders per render node) |
| `login.vue`, `setup.vue` | `/login`, `/setup` | login; first administrator (only while no administrator exists): name, password and confirmation with `PasswordChecklist`, submit disabled until all met |
| `NotFound.vue`, `empty_page.vue` | catch-all | 404, placeholder |
| `settings/audio.vue` | `/settings/audio` | default output, per-device volume and mute |
| `settings/display.vue` | `/settings/display` | one button per output, Identify, resolution and refresh rate (keep or revert), Reset, orientation, flip, `ScreenControl`, `TouchMapping` |
| `settings/remote.vue` | `/settings/remote` | server or client role, clients, pairing, adoption, leave or forget; fingerprints shown as 7 words (`components/FingerprintWords.vue`, hex in the tooltip) |
| `settings/users.vue` | `/settings/users` | accounts, permissions, add, password and delete dialogs with `PasswordChecklist`, login page user list switch, Certificates card (`allow_insecure_certs`) |
| `settings/timers.vue` | `/settings/timers` | scheduled jobs (shutdown, reboot, suspend, screen on/off) |
| `settings/network.vue` | `/settings/network` | hostname, devices, saved connections, Wi-Fi scan and connect |
| `settings/updates.vue` | `/settings/updates` | One card: A/B slots, the Raspberry Pi group (`components/FirmwareGroup.vue`, Raspberry Pi only: subtitle "Raspberry Pi", rows Firmware and EEPROM, button "Update firmware", "Restart"), then the actions: Check updates (the system and, on a Raspberry Pi, the firmware and EEPROM in the archive: `Settings/Update/check` and `Settings/Firmware/check(source='archive')`), Upload of a bundle (`utils/bundleUpload.js`), Cancel, Download / Install and restart / Confirm; automatic policy in a second card. The comparison of the firmware with the running system is made by the node by itself (no button); the chip System or Online tells where an offered update comes from; `Settings/Firmware/status` |
| `settings/backup.vue` | `/settings/backup` | backup, restore, reset of parts |
| `settings/datetime.vue` | `/settings/datetime` | server time zone (searchable selector), NTP switch and status |

Components (`webui/src/components/`): `PasswordChecklist` (live rule rows, see Rules and gotchas), `FloatingWindow` (draggable, resizable, minimisable; base of terminal and screen), `TerminalWindow` (xterm.js), `VncWindow` (noVNC), `WindowTaskbar` (32 px strip), `NotificationMenu`, `NotificationToasts`, `NavProgress`, `ProgressLine`, `Callout`, `SuspendDialog`, `CardColumn`, `WindowLayout`, `PaneTree`, `TickerSettings`, `TickerSources`, `AssetPreview`, `ScreenControl` (DDC/CI, CEC, Wake-on-LAN, serial, GPIO), `TouchMapping`, `ViewerDetail` (window dialog: Audio, Interaction, Maintenance, Layout and panes), `ViewerInteraction`, `ViewerKeyboard`, `ViewerMaintenance`, `ViewerCore.js` (DOM-free helpers of the Viewers page).

Progress and call-outs: `ProgressLine` is the one linear indicator (Material Design: 4 px rounded track, label and percentage above the bar, caption below, never text inside the bar; `percent` null is the indeterminate animation); the Updates page, the Raspberry Pi card, the bell and the pop-ups use it. `NavProgress` shows the operation in progress at the right of the app bar, before the Terminal button: the upload of a file (`uploadState` of `utils/bundleUpload.js`, known only to the browser) or else the first notification that has a bar (title, percentage, thin bar; a click opens its `link`); a ring with the percentage below 1280 px. A notification with a bar is not listed in the bell and has no pop-up (the app bar shows it); its result, once the operation ends, is a normal notification. `Callout` is the Markdown alert block (note, tip, important, warning, caution: coloured bar, icon and title, text). Versions are ordered by `utils/version.js` (a port of `vercmp` of `unitotem-update`: runs of digits by value, `~` before the end, as dpkg; the same table is tested on both sides). The Updates page shows `Warning: Slot A runs an older version than slot B.` under its title when the running slot is older than the other one, and keeps it while an upload or an operation runs (the other slot reads empty meanwhile). The bar of an uploaded bundle is titled "Installing the update file" (`status.bundle`, set by the manager while it runs).

## Navigation
- Top bar: terminal and screen buttons (admin, node plugin only), notification bell, theme cycle (light, dark, auto), reboot, suspend, power off (each with its permission), user menu.
- Drawer: Scheduler, Viewers, Settings (one entry per tab the user may open), Info. Footer: display size, version.
- A page mounts only when the user and permissions are known. A forbidden route redirects to the first allowed page.
- Settings tab permission keys: audio `Settings/Audio/devices`, display `Settings/Display/displays`, remote `Settings/Remote/mode`, users and backup `Settings/Security/users`, timers `Settings/Timers/jobs`, network `Settings/Network/devices`, updates `Settings/Update/status`, date and time `Settings/DateTime/status`.

## How it works
- Load: the server renders the shell with `window.__INITIAL_STATE__` and `window.__BOOT_ID__` (`manager/templates/base.html`); `main.js` mounts `App.vue`.
- Socket: `base.vue` opens `/ws`; on open it sends commands registered with `init`, then `Settings/Display/bounds` (node plugin, `viewer_id: local-webview`), then runs `onOpen` callbacks.
- Reads: `api.X.Y.on(cb, {init})` or `api.X.Y.use({pick, initial})`. The server pushes state, pages never poll.
- Writes: `api.X.Y.z(args)` is fire-and-forget; the page updates when the server pushes the new state.
- Permissions: `/api/schema` loaded at mount; `canCall(path, user)` hides menus and controls; the server checks every call.
- Pairing: every certificate fingerprint (own, clients, requests, server, adoption dialog) is shown as `fingerprint_words` joined by spaces; the colon-separated hex is the `title` tooltip. A discovered node that is already paired and offline (`known`) shows a "Paired, offline" chip and "Re-pair" instead of "Adopt"; the dialog then reads "Re-pair this device?" (known = `probe` node id is in `clients`). The adoption dialog shows the probed device's words under "Check these words on the device" and sends the hex `fingerprint` to `adopt`.
- Errors: a reply with an `error` key goes to the snackbar (every error, and console) in `base.vue`. Page listeners (`.on`) never get it; it is emitted as the window event `unitotem:api-error` (`detail` = the reply, `target` = the failed command). Pages reset their state with `onApiError(target, cb)` (network, updates, remote).
- Reconnect: the socket reopens after 0.5 s, doubling up to 3 s while the server does not answer (reset on open). The overlay "Reconnecting..." shows only after 2 s without a connection; the app bar border changes at once. Close reason `Not Authenticated` reloads (goes to login).
- Notifications: bell and pop-ups show `Notifications/list`. A click runs the default action if any, marks read, opens `link` if it is a same-origin path.
- Windows: floating windows register in `windows.js` and show in the taskbar; minimised ones keep state.
- Terminal: `POST /terminal/token`, then `/terminal` websocket; closes with the window.
- Screen: `POST /vnc/token`, then `/vnc` websocket (noVNC). View-only by default; control chosen per session, never stored. Sends `{"activity":1}` every 5 s.
- Scheduler: selecting a playlist requests `assets`, `current`, `default_duration`. Upload `POST /api/scheduler/upload` per file, after a header check of every video (`utils/mediaProbe.js`: Mediabunny for MP4/MOV/WebM/MKV, MediaInfo WebAssembly loaded only for AVI, WMV, MPEG-TS and what Mediabunny cannot read; each reads the start and the end of the file only) judged by `utils/mediaAssess.js` against the rules of `Scheduler/media_limits`; a clip that may drop frames or does not play opens a dialog (file, reason, a better format) with Cancel and Upload anyway, a file no reader understands uploads without a dialog; download `GET /uploaded/<name>`. Reload re-requests `playlists`, `files` and the selected playlist; its icon turns once (500 ms). A failed upload shows an error snackbar with each file and the server `detail`. Deleting a playlist, a timer, or a file used by a playlist asks in a `v-dialog` (the file dialog lists the playlists using it); there is no native `confirm()`.
- Viewers: rows are playlists, columns windows (`Viewers/list`); a cell toggles the playlist of a window. A window name opens `ViewerDetail` (sound, interaction, maintenance, layout and panes). Area and panes are edited in `WindowLayout.vue`, pushed back by `Viewers/layout`.
- Date and time: the clock is drawn in the browser (1 s tick) in the server zone. The zone selector is searchable. The NTP switch shows a status chip; it is disabled with a hint when `CanNTP` is false. Controls are disabled while a call is pending and always show the server value.
- Slot rows: one row per slot on wide screens; on `smAndDown` (below 960 px) two rows ("Slot A", then version, chips on one nowrap line and the action); below 600 px the action is an icon button with a title. The action row of the card wraps (`flex-wrap`).
- Raspberry Pi group: the firmware and the EEPROM are compared with the running system by the node by itself; "Check updates" of the card also reads the archive (`archive`) and the group waits for that check (`defineExpose`: `runCheck`, `checking`, `busy`; the button is disabled meanwhile). A chip `System` or `Online` beside Update available shows `files.source` or `eeprom.source`. "Update firmware" applies the files and the EEPROM that offer an update with the source of the cached check; without a check the reply is `no-check` (text "Check first") in the group's error alert. Below 960 px a row is two lines (name, then version and chips).
- Firmware card: the Firmware row shows `files.installed`, "Custom" or "Custom (from <package>)" (`files.custom`, `files.package`), "-" when unknown, with the Update available / Up to date chip; the EEPROM chip reads "Restart pending" while `eeprom.pending`. The Update dialog ("Update and restart?") sends `restart: true`; a user without the `power` permission gets "Update firmware?" with the restart warning and `restart: false`. The Restart button shows while `reboot_required` and no automatic restart is pending (`restart_pending`).
- Updates: `Settings/Update/status` is read at mount (`init`) and pushed by the server (progress watch, once after each command), so a reload shows an operation in progress. Progress in `status.op.progress`. The bar shows title, phase or size, percent and `about N s left`, with the `NN / NN MB` caption under it (the only text under the bar), for every operation, including one the node started itself (a repair after boot). Every control is disabled, not hidden, while an operation runs; Cancel is enabled only then; policy controls stay enabled. Install and slot switch need confirmation dialogs.
- Upload: the Upload button (`mdi-upload`, icon only below 600 px) sends one signed bundle `unitotem-<version>-<arch>.update` as the raw body (`POST /update/upload`). Disabled while an operation runs, while uploading, or without `Settings/Update/fetch`. `Uploading` with bytes and total shows until the pushed updater progress takes over (`install-bundle`, shown as a download). Success shows no banner: the pushed status offers the new version with Install and restart. An error is a banner: the sentence for its code (`ERROR_TEXT` in `utils/bundleUpload.js`), else the server text; `busy` is a warning.
- Bell and pop-ups: a progress notification uses the progress icon (`mdi-progress-download`), not the alert icon, and does not colour the bell badge. An uploaded bundle's progress is the updater's `install-bundle` progress, shown as a download.
- Backup: `GET /backup?parts=...` download, `POST /backup` (multipart) restore, `DELETE /backup?parts=...` reset; parts from `GET /backup/parts`.

## Interfaces
Websocket `/ws` (session cookie):
- Client to server: `{"target": "Settings/Network/devices", ...args}`. No request ids.
- Reply types (`manager/api/ws/responses.py`): `WSResponse` goes to the sender only, `WSBroadcast` to every client, `WSMulticast` to named users.
- On connect: `{"target": "connected", "boot": "<id>"}`. A boot id different from `__BOOT_ID__` triggers a fresh reload.
- Error: `{"target": "<target>", "error": "<text>", "extra": "<traceback or details>"}`.
- `/terminal`: first frame `{"token": ...}`, then raw I/O; resize `{"resize": [cols, rows]}`. `/vnc?output=NAME&control=1`: first frame `{"token": ...}`, then RFB.
- `GET /api/schema`: `{"<Path/Function>": {"params": <JSON Schema>, "permissions": [..] | null}}`; `null` = any logged-in user.

HTTP endpoints:

| Endpoint | Use |
|---|---|
| `POST /auth/token` (form: username, password, remember_me) | login |
| `GET /login/users`, `GET /logout` | user list on login (its only source), logout |
| `POST /setup` (JSON username, password) | first administrator; 404 once an administrator exists |
| `POST /api/scheduler/upload` (multipart `files`) | 201 per stored file |
| `POST /update/upload?name=<bundle>` (raw body, admin) | update bundle upload; reply is the updater's answer or `{error, error_code}` |
| `GET /uploaded/<name>` | download, preview |
| `GET /backup/parts`, `GET /backup?parts=`, `POST /backup`, `DELETE /backup?parts=` | backup, restore, reset |
| `POST /devtools/open` (`window_id`) returns `{path}` | developer tools tab |

API groups (`api.*`, names as in the schema):
- Scheduler: push `playlists`, `assets`, `current`, `files`, `default_duration`. Commands `create_playlist`, `rename_playlist`, `set_default_playlist`, `delete_playlist`, `set_default_duration`, `add_url_assets`, `add_file_assets`, `edit_asset`, `delete_asset`, `copy_assets`, `move_assets`, `reorder_assets`, `goto_asset`, `media_limits`, `next_asset`, `previous_asset`, `delete_files`.
- Viewers: push `list`, `layout`, `audio_outputs`, `screensaver`, `refresh`, `keyboard`, `language`. Commands `assign_playlist`, `unassign_playlist`, `set_audio_output`, `set_keyboard`, `set_language`, `set_screensaver`, `set_refresh`, `refresh`, `set_area`, `split_pane`, `close_pane`, `set_split_ratio`.
- Settings: push `info`. `AcpiStorms`: `list()`, push `list` (`storms`). `Audio`: `devices`, `set_default_device`, `set_volume`, `set_mute`. `Display`: `displays`, `bounds`, `orientation`, `flip`, `allow_insecure_certs`, `gpu_feature_stats`, `video_decoders`, `set_orientation`, `set_flip`, `set_allow_insecure_certs`. `Screens`: `screens`, `identify` (power), `gpio_lines`, `probe`, `configure`, `set_power`, `set_input`, `set_volume`, `set_mute`. `Outputs`: `outputs`, `set_mode`, `confirm_mode`, `reset_output` (admin). `Touch`: `devices`, `setup`, `start_setup`, `confirm_setup`, `cancel_setup`, `reset`, `forget`, `set_output`, `set_orientation`.
- Settings `Network`: `hostname`, `set_hostname`, `devices`, `connections`, `connection_details`, `active_connections`, `has_wireless`, `wireless_enabled`, `set_wireless_enabled`, `wireless_networks`, `connect_wifi`, `default_wlan_device`, `activate_connection`, `deactivate_connection`, `edit_connection`, `delete_connection`.
- Settings `Remote`: `mode`, `probe`, `become_client`, `become_server`, `adopt`, `request_pairing`, `cancel_pairing`, `approve_request`, `reject_request`, `set_client_enabled`, `unpair_client`, `leave_server`, `forget_server`.
- Settings `Security`: `current_user`, `users`, `password_policy`, `login_user_list`, `add_user`, `delete_user`, `set_user_password`, `set_user_permissions`, `set_login_user_list`. `Timers`: `jobs`, `add_job`, `edit_job`, `delete_job`, `set_job_enabled`. `Update`: `status`, `availability`, `check`, `fetch`, `apply`, `confirm`, `cancel`, `rollback`, `copy_to_other`, `set_policy`. `Firmware`: `status`, `check(source)` (`system` or `archive`, another value `bad-argument`), `apply`.
- Settings `DateTime`: `status`, `set_timezone`, `set_ntp`.
- Power: `suspend_support`, `reboot`, `poweroff`, `suspend`. Notifications: push `list`; `mark_read`, `dismiss`, `dismiss_all`, `invoke`. Ticker: push `sources`, `settings`, `preview`; `add_source`, `edit_source`, `delete_source`, `enable_source`, `fetch_now`, `set_settings`. Vnc: push `outputs` (`{outputs, available}`).

Payload fields used by pages:
- Scheduler item: `uuid`, `name`, `url` (`file:<name>` for uploads), `media_type` (0 web, 1 image, 2 video, 3 audio, -1 unknown), `duration` (s, 0 = forever), `pages`, `enabled`, `fit` (0 contain, 1 cover, 2 fill), `bg_color` (null = auto), `ena_date`, `dis_date`, `volume` (0-1), `muted`, `zoom` (0.25-5), `allow_pinch_zoom`.
- Viewer window: `window_id`, `width`, `height`, `screen_name`, `assigned_playlist`, `audio_output`, `keyboard {enabled, button_position, layout}`, `screensaver {enabled, home_url, idle_timeout}`, `refresh {refresh_after_idle, refresh_schedules}`, `orientation` (0-3), `flip` (0 none, 1 horizontal, 2 vertical), `layout {area, tree, main, panes}`.
- Timer job: `uuid`, `command` (`pwr`, `reb`, `sus`, `scr_on`, `scr_off`), cron fields as strings (`hour`, `minute`, `day_of_month`, `month`, `day_of_week`), `output`, `mechanism`, `wake` (`sus` only).
- Update status: `slot`, `other_slot`, `current_version`, `other_version`, `default_slot`, `running`, `armed`, `trial`, `pending_confirm`, `staged`, `op {progress {phase, percent, eta_s}}`, `auto.policy {mode, time}`, `last_result`.
- Network page: a wired interface opens its settings from its row (a click or the cog): Automatic or Manual (IP address, prefix, gateway, DNS servers); Save (`configure_interface`) creates or updates the interface's own profile `Wired <interface>` and connects it; when the address of a connected interface changes the dialog "Address changed" offers the new address. A Wi-Fi row with a saved profile opens that profile's editor. `unitotem-fallback` shows as "Automatic (default)" and its edit and delete buttons are disabled. The lists follow NetworkManager by themselves (pushed `devices`, `connections`, `active_connections`).
- Network device state: NetworkManager `NM_DEVICE_STATE` (100 connected, 120 failed, 40-90 connecting); device type 32 has no connect or disconnect actions.

Globals and storage:
- `window.__INITIAL_STATE__`: `hostname`, `ip_addr`, `os_vers`, `ut_vers`, `plugins`, `src` (post-login target), `show_users` (sent to login; `login.vue` does not read it), `rules` (setup: the password policy spec, `passwords.rules_spec()`). Also `window.__BOOT_ID__`, `window.utKeyboard`, `window.utTicker`.
- `localStorage`: `themeMode` (`light`, `dark`, `auto`), `last_user`. `sessionStorage`: `unitotem-chunk-reload`, `unitotem-boot-reload`.
- Keyboard config `{enabled, button_position, layout}`; positions are the 8 edge names.

Build and dev:
- Build: `cd webui && npm ci && npm run build` writes `manager/static/` with `manifest.json`.
- Entries: `main`, `keyboard`, `ticker`, `pdf`; the last three are loaded by the viewer page.
- Dev: `npm run dev` on port 3000; non-module requests go to `UNITOTEM_BACKEND` (default `https://localhost`) with header `X-Unitotem-Vite-Dev: 1`.

## Rules and gotchas
- The websocket API is id-less by design; do not add request or response correlation.
- Error replies never reach page listeners: a page clears a busy flag on failure through `onApiError` (the window event), never by waiting for a success reply.
- State flows one way: server pushes, pages read. Screen and window changes arrive as events, never by polling.
- Pages are not mounted before the user is known and allowed (`routeAllowed`, `base.vue`).
- The permission list of `settings/users.vue` mirrors `UserPerms` (`scheduler`, `audio`, `power`, `admin`); `admin` implies all, enforced client-side too. Kept equal to `UserPerms` and `api.d.ts` by `tests/users-permissions.test.mjs`.
- Cron fields are comboboxes, not selects: `*/15`, `1-5`, `0,30` must round-trip.
- Viewers page: controls a user may not use are disabled, not hidden (`canCall`); the server still checks. The area editor, the ticker settings and RSS sources are admin only and hidden for the others (`v-if`).
- Display page: Identify, Reset, resolution and refresh are disabled without their permission. The keep-or-revert bar counts down from `pending.revert_at` (Unix seconds); Keep sends `confirm_mode`. Orientation and flip go to the window whose `screen_name` is the selected output. No scale control.
- Display page sections: `ScreenControl` takes prop `screen`, `TouchMapping` prop `output`; a touch device on automatic is listed under every screen.
- Info page: a temperature above 300 °C is grey: an unset hwmon limit reports a sentinel (65261.85 °C on an NVMe drive). The value stays visible.
- Info page, Video decoding card: one block per DRM render node (`Settings/Display/video_decoders`, read on load, broadcast to every page): GPU name, kernel driver, libva vendor string, monitor icon when the node's GPU drives a connected output, one chip per hardware-decodable codec (H.264, HEVC, VP9, AV1, MPEG-2, VP8, MJPEG, VC-1), a red chip with the short error (`timeout`, `libva missing`, driver text) when the probe failed, a disabled `None` chip when no codec is listed, and an `Active` or `Off` chip per node (the GPU was running or runtime-suspended just before the probe). The refresh button probes again (`refresh: true`). Independent of the Graphics card, which shows Chromium's feature status.
- Info page: one warning per ACPI event the storm guard masked (`Settings/AcpiStorms/list`, read on load, pushed on change). Wording and dates: `webui/src/acpi-storms-core.js` (`npm test`). No dismiss: the alert stays while the record lists the event. A first seen before 2024-01-01 (clock not set) shows no date.
- Colours use Vuetify 3 names (`error`, `red-darken-1`); text buttons use `variant="text"`.
- Network: `edit_connection` and `delete_connection` answer with `connections` (the saved list); a failed `edit_connection` clears the saving state through `onApiError`.
- Keyboard and ticker are separate entries loaded by the viewer, not Vue pages; they publish on `window`, do not rely on chunk exports.
- Layout-editor drags listen on `window`, not on the grabbed element; UI tests send mouse events with `buttons` set.
- The RSS crawl moves by compositor transforms only; no per-frame JavaScript positioning.
- Stale tabs: a failed chunk load reloads once per 10 s (`main.js`); a different boot id reloads once per id (`base.vue`).
- The taskbar sets `--taskbar-height`; bottom-anchored elements read it.
- Notification links: paths starting with `/`, never `//`.
- Every page route is listed in `routes.js` (`main.js` imports the table); an unlisted page is not reachable.
- API calls take ONE object: `api.X.y({a, b})`. Positional arguments give a pydantic `unexpected_keyword_argument` error.
- Scoped styles of `FloatingWindow` do not reach slot content: buttons put in the titlebar slot carry their own CSS (`VncWindow` does). The 8 resize grips (`.resize-handle`) sit over the border.
- Moving or resizing something inside the viewer page (keyboard) uses pointer events directly, not interact.js or similar: page content is rotated and flipped with CSS and those libraries do not follow a transformed parent. `keyboard.js` limits (`KEEP_PX` = 160 px of the panel width and its header always stay on screen, minimum size, header never shrinks) are applied after every gesture, screen size change and rotation.
- `npm run build ... | tail -1` hides a failing build: read the whole output. A backtick inside a CSS comment within a template literal of a Vue or keyboard file breaks the build.
- English only, comments included.
- Password form (setup, add user, change password): `PasswordChecklist` (props `spec` = server spec, `password`, `username`, `confirm`; `confirm` undefined = no match row; emits `valid` at mount and on change) shows one row per spec rule, met or not met. It only shows the rules: the server decides. `spec` null shows nothing and reports not valid. The inputs take `maxlength` = `max_length` characters.
- Checklist rows wrap onto a second line (no truncation, no horizontal scroll) in the 400 px dialogs and at 360 px; the dialog text areas clip horizontal overflow.
- Users page: the trash icon opens a `Delete <username>?` dialog (Cancel focused, Delete in the error colour); `delete_user` is sent only on Delete.
- Buttons stay disabled until the checklist reports valid (and the name is filled, for setup and add user): unavailable, not hidden.
- Server refusals: `Password refused` with `extra` (list of reasons) shows in the snackbar, one reason per line (`base.vue` `errorMessage`). `setup.vue` shows the same list (`detail`) in an alert above the form.
- Timer mutations (`add_job`, `edit_job`, `delete_job`, `set_job_enabled`) never edit the list locally: the backend answers each with a fresh `jobs` push and the listener rewrites the list.
- `ScreenControl` lists every mechanism of a screen; an unavailable one stays visible (outlined chip) and its tooltip shows the reason.

## Tests
- `cd webui && npm test` (`node --test tests/*.test.mjs`): `ticker-core.js`, and `password-rules.js` against `manager/tests/password_vectors.json` (same vectors as pytest); `bundle-upload.test.mjs` (bundle name, error text per upload code, `utils/bundleUpload.js`); `users-permissions.test.mjs` (permission lists of `UserPerms`, `api.d.ts` and `users.vue`); `viewer-core.test.mjs` (`ViewerCore.js`). `npm run lint` (eslint, runs with `--fix`).
- Login errors (wrong password, 429, hidden user list, network down) were checked in headless Chrome against a mock; not part of `npm test`.
- UI tests check visibility by computed `display` or `aria-expanded`, not DOM presence: a hidden `v-badge` keeps its text in the DOM and a `v-menu` content stays after its first opening.
- After changing an API function: `.venv/bin/python tools/gen-api-types.py` regenerates `webui/src/api.d.ts`.
- Browser tools against a running node: see [testing.md](testing.md).

- Monitor control card, per screen: a brightness slider with icon and percentage (`src/brightness-core.js`). Disabled with a short caption when the output has no control, the user lacks `power`, or the screen is off ("Applied when the screen is on"). While dragging, values go out at most every 200 ms; the final value is sent on release; the thumb holds until the `brightness` update arrives or 3 s pass.
- `utils/fileDrop.js`: pure helpers for the Scheduler drags (`hasFiles`, `droppedFiles` skipping folders, `dragNames`, `insertIndex`), tested in `tests/file-drop.test.mjs`.
- Scheduler page: files dropped from the desktop anywhere on the page (default prevented, the Files card shows a drop state) go through the same path as Upload (header check, video warning, upload). A file row dragged into the playlist (pointer events: the whole row for mouse and pen, the handle for touch) is added at the drop position through `Scheduler/add_file_assets` `position`; a drag of a selected file carries the whole selection; Escape cancels.
- Ticker card: an Enabled switch applies at once (`Ticker/set_settings` with the saved settings and only `enabled` changed) and follows the `Ticker/settings` push; Configure opens the full settings. The card is administrator-only, like every `Ticker/*` call.
- Scheduler page, Files card: a click on a row opens the preview; selection is the checkbox only (its click does not reach the row); drag and drop is unchanged.
- Gotcha: Vuetify's checkbox input overlaps a neighbouring prepend icon; a touch handle next to it needs `position: relative; z-index: 1`.
- Floating windows: the usable area is the visual viewport below the app bar and above the taskbar (`utils/windowGeometry.js`, recomputed on `visualViewport` resize and scroll, so the soft keyboard shrinks the window). Below 600 px a window is inset 8 px with no drag or resize grips; Maximise fills the area under the app bar; a window wider than the area is cut to it.
- Terminal: on a coarse pointer it is not focused at open (that would raise the keyboard); a tap or the title-bar keyboard button focuses it, and the button hides the keyboard again. With the keyboard open a row of Esc, Tab, Ctrl (sticky) and the arrows shows under the terminal.
- Gotchas: a title-bar button that depends on focus must cancel `pointerdown` and `mousedown`, or the tap blurs the terminal first. noVNC is imported before the websocket exists: the server speaks first and early bytes are lost.


- Scheduler Reload (toolbar): reloads the web page shown in the viewer for the selected playlist (`Scheduler/reload_pages`, logic in `utils/reloadPage.js`). Disabled unless the playlist's current asset is a web page. The icon turns until the server answers; the snackbar "No web page is showing" appears when no pane was asked.
- Phone sizes: the pre-login cards are `min(450px, 100%)` (login) and `min(520px, 100%)` (setup): a fixed width inside a `v-col` widens the column past the viewport. Settings cards in a `flex-column` root use `ma-4` with `width: calc(100% - 32px)` (gutter 24 px = 8 main padding + 16, vertical gap 16 px). Below 600 px the playlist tabs have their own row. On a coarse pointer (`@media (pointer: coarse)`, unscoped style in `base.vue`) buttons and inputs are at least 40 px and small text at least 12 px, the floating-window title bar is 40 px, and the playlist row handle is always shown with Sortable `force-fallback` (native drag needs a long press on Android).
- Verified on an Android emulator (Chrome 134, real `adb input`): upload through the file picker, drag from Files to the playlist and reorder by the touch handle, Reload, the ticker switch, Terminal with the real soft keyboard (the window shrinks to the visual viewport, extra keys row), Screen window. Non-administrators do not see the ticker card or the area, pane and ticker editors (permission, hidden by design like Settings, Terminal and Screen).
- Viewers page: the News sources card and the RSS ticker section of the window dialog show for users who may call `Ticker/sources` and `Ticker/set_settings` (`canCall`, the `scheduler` permission); the area and pane-tree editors show for administrators only.
