# Telemetry: design and data-protection note (for legal review)

Not legal advice. [V] = verified at the URL, [I] = inference.

## 1. Data allow-list
Sent once a week: product version; image slot-independent build id; architecture (amd64/arm64); hardware class (Pi 3/4/5, or CPU vendor + generation for PCs); OS/kernel major version; week number (coarse).
Error report (on occurrence, rate-limited): component name, exception class, code location (file:line or hash), version. Optional benchmark: video decode and render score, coarse hardware class.

Explicit exclusions: no stored or generated device ID, no serial, MAC, hostname, machine-id; no IP address kept; no URLs, playlists, content, SSIDs, account names, location or timezone; no error message text, arguments or stack variables; no free text.

## 2. Design
- Count by schedule: each device sends one request per week; the server counts requests per (version, hardware class). No identifier exists, so no de-duplication and no history per device. [I] Timing jitter is random, so a device cannot be followed.
- Error signature: hash of exception class + code location only, computed on the device.
- Aggregation: the receiving endpoint drops the source IP at the edge (no access log of IPs, or truncated), increments counters, stores no raw requests.
- Retention: counters kept indefinitely (aggregate); raw requests none.
- k-anonymity: a combination is published only if seen from at least 10 requests per week; smaller cells are merged into "other". [I] The threshold is a design choice, not a legal value.
- Open protocol and server code, payload documented, `unitotem-telemetry --show` prints the next payload, one setting turns it off (UI and file).

## 3. Legal reasoning
Solid:
- Anonymous data is outside the GDPR; identifiability is judged by the means reasonably likely to be used (recital 26) [V: https://gdpr-info.eu/recitals/no-26/].
- CJEU C-413/23 P (EDPS v SRB, 4 Sept 2025) set aside the General Court; commentators read it as confirming that pseudonymised data can be non-personal for a recipient who cannot re-identify, assessed case by case [V as summary only: https://www.goodwinlaw.com/en/insights/publications/2025/09/alerts-technology-dpc-personal-data-or-not ; court text https://eur-lex.europa.eu/eli/C/2025/5551/oj/eng not read]. Breyer (C-582/14): a dynamic IP can be personal data if legal means to obtain the extra information exist [I from memory, not re-checked].
- EDPB Guidelines 2/2023: art. 5(3) ePrivacy applies when software installed on the device proactively calls an API to send information; it does not require personal data (para. 33) [V: https://www.edpb.europa.eu/system/files/2024-10/edpb_guidelines_202302_technical_scope_art_53_eprivacydirective_v2_en_0.pdf]. A static outbound IP can count as information from the terminal (para. 55) [V, same URL]. The Guidelines expressly do not analyse the exemptions (para. 56) [V].
- Hence a weekly report sent by our software is within art. 5(3) scope [I]; it needs consent unless "strictly necessary for a service explicitly requested". [I] Statistics, bug and hardware surveys are generally not strictly necessary; an update-check carrying version and hardware class is closer to necessary only if used solely to deliver the update, not to count devices.

Uncertain:
- Default-on without prior consent probably conflicts with art. 5(3) for telemetry sent from the device [I]. Data minimisation does not remove the consent duty, since art. 5(3) is independent of the GDPR.
- Italy: the Garante's 2021 cookie guidelines treat analytics as technical (no consent) only for aggregated statistics with identification-reducing measures, no combination with other data, no sharing [V via secondary source: https://www.cybersecurity360.it/legal/privacy-dati-personali/cookie-le-nuove-linee-guida-del-garante-privacy-ecco-cosa-cambia-e-come-adeguarsi/]. This is by analogy: it concerns cookies on one site/app, and a commentator calls the stance increasingly isolated. [I] Primary text not read.
- Devices are run by organisations (legal persons are protected by ePrivacy, para. 29) [V].

## 4. Comparable projects
| Project | Default | Collected |
|---|---|---|
| Debian popularity-contest | opt-in [V: https://sources.debian.org/src/popularity-contest/1.61/default.conf] | package list, access times, weekly |
| Homebrew | notice, then on [V: https://docs.brew.sh/Analytics] | package names, OS, arch, version; no user ID or IP field; 365-day retention |
| Home Assistant | opt-in, asked at onboarding [V: https://www.home-assistant.io/integrations/analytics/] | install UUID, version, country, optional usage and Sentry crashes |
| Ubuntu Report | box ticked by default before 25.10, then Ubuntu Insights, opt-in [V single secondary source: https://discourse.ubuntu.com/t/ubuntu-insights-how-telemetry-is-changing-on-ubuntu-desktop/73442] | hardware, partitions, approximate location |
| Firefox | not verified | not verified |

## 5. Decision and implementation
Opt-in (option C of the design review, user decision 2026-12-07): one short choice at first setup (after the administrator account is created) and the same switch in Settings, Usage data. Nothing is recorded or sent before the administrator chose Share; the choice is a node setting (`telemetry.json`) and a backup part; a reset or an upgrade without an answer asks again, to administrators only, until answered. Turning it off stops sending at once and deletes what was waiting.
- Report, once per ISO week at a random moment, at most one attempt per UTC day, silent on failure: `schema`, `week`, `version`, `build` (date), `arch`, `hardware` (Pi model, or CPU vendor and generation), `os` (Debian major), `kernel` (major.minor); optional `errors` (up to 10 of `{class, where}`, `where` = 16 hex of a hash of the exception class, the file path relative to the manager and the line, computed on the device, no message text) and `benchmark` (numbers only: `decode_h264_fps`, `decode_hevc_fps`, `decode_vp9_fps`, `decode_av1_fps`, `render_fps`, `decode_score`, `render_score`, from the built-in benchmark). At most 2048 bytes, built from an allow-list and validated on send and on receipt (`utils/telemetry/schema.py`, a byte-identical copy in the receiver).
- Sender: https only (http to loopback for tests), TLS verified, no redirects, 10 s timeout, 1 KiB read limit; the URL has no credentials, query or fragment. The receiving address is the setting `telemetry_url` (environment `TELEMETRY_URL` or option `--telemetry_url`); empty means nothing is sent and Settings shows "No receiving server".
- The node keeps only the ISO week it last sent, the day of the last attempt and the pending signatures. Error signatures come from a loguru sink and `sys.excepthook`/`threading.excepthook`, only for frames inside the manager's own code, de-duplicated and capped.
- `unitotem-telemetry --show` prints the exact next report, `--status` the choice; Settings, Usage data, "What is sent" shows the same payload. Core API: `Settings/Telemetry/status` (any user: `{choice, configured}`), `set_choice(share)` and `payload()` (administrators), every change pushed to the administrators' pages.
- Receiver (`unitotem-manager/tools/telemetry-server`, standard library and sqlite): counts per (week, version, arch, hardware class), per (week, version, hardware, error class, hash) and benchmark sums per (week, hardware, field); stores no request, address or timestamp finer than the week; accepts the current week and its two neighbours; `GET /v1/stats?week=` publishes only cells of at least 10 reports (smaller ones merged into "other", itself published at 10 or more); one global token bucket (20 per second, burst 100); no access log; TLS and per-address limits belong to the reverse proxy (`access_log off`, `limit_req_zone $binary_remote_addr`).

## 6. First-setup notice
EN: "Help improve UniTotem by sending anonymous data once a week: version, hardware type and error codes. No content, no identifiers." Buttons: **Share** / **Do not share**, equal weight, none preselected.
IT: "Aiuta a migliorare UniTotem inviando ogni settimana dati anonimi: versione, tipo di hardware e codici di errore. Nessun contenuto, nessun identificativo." Pulsanti: **Condividi** / **Non condividere**. The web UI has no translation mechanism: only the English text is shown.

## 7. For a lawyer or DPO
1. Does art. 5(3) (Italian transposition, art. 122 Codice privacy [I]) apply, and is any part "strictly necessary"?
2. Can default-on stand with a notice, or is consent required?
3. Is the data anonymous given the server sees the IP transiently (SRB, Breyer)?
4. Is the Garante's analytics position transferable to device software?
5. Who is the controller: project, or each deploying organisation?
6. Information duty if data is personal; transfer location of the server.
7. Wording of the notice and k threshold.
