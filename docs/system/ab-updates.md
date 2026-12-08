# A/B whole-image updates

Paths: relative to the repository root.

Whole-image OTA on two ROOT slots: fetch, arm, one-shot trial boot, health-gated confirm, rollback, self-repair, automatic policy. One CLI: `unitotem/files/unitotem-update` (Python 3, `--json`), installed as `/usr/sbin/unitotem-update`. Layout 2 (A/B) only.

## Files

| Path | Role |
|---|---|
| `unitotem/files/unitotem-update` | CLI and all A/B logic |
| `unitotem/files/unitotem-update-auto.service` | oneshot `unitotem-update --json auto`; `Nice=19`, idle IO, `TimeoutStartSec=2h` |
| `unitotem/files/unitotem-update-auto.timer` | 10 min after boot, then every 10 min |
| `unitotem/files/unitotem-boot-ok` (+ `.service`) | Runs `unitotem-update --json boot-ok` on every boot, every layout: health gate and boot counter ([boot.md](boot.md#boot-counter)); trial confirm on A/B |
| `unitotem/files/grub-ab-entries` | `/etc/grub.d/10_unitotem_ab`: `slot-a`, `slot-b`, `slot-a-recover`, `slot-b-recover`, `ota-recovery`; `fallback` list |
| `unitotem/files/grub-default` | `/etc/default/grub`; A/B sets `GRUB_DEFAULT=saved`, `GRUB_SAVEDEFAULT=false` |
| `unitotem/files/grub-ota-entry` | Single-root recovery entry (`45_unitotem_ota`); not on A/B |
| `unitotem/files/unitotem_identity.py` | Account merge, `/usr/lib/unitotem/` |
| `unitotem/files/ota-preserve.list` | `/etc` whitelist |
| `unitotem/files/unitotem-boot-orientation` | Panel orientation on both slots |
| `unitotem/stage3-image.sh` | Ships `/usr/share/unitotem/esp-grub.cfg` and the recovery set `/usr/share/unitotem/recovery/` |
| `deploy/script/ota-engine.sh` `slot_pick()`, `heal_dup_label()`, `pin_root_dev()`, `cmd_init_premount()`, `ab_failover()` | initramfs half of self-healing and of duplicate labels ([boot.md](boot.md#boot-decision-initramfs-both-backends)) |
| `tools/release/unitotem-release` | Builds slot images and manifest (`release.md`) |

## How it works

`cur` = `unitotem.slot=` on the cmdline; `other` = the inactive slot. State: `slots.json`.

- **check**: fetch `keys.json`(+`.sig`), verify with `root.pub`; reject `seq` below stored `keys-seq.json`. Fetch `manifest.json`(+`.sig`), verify against any key in `keys.json`; reject `min_updater` > 1. Store the new seq last.
- **fetch** (detached unit `unitotem-update-fetch`; `--foreground` inline):
  1. Checks: layout 2, version newer in dpkg order (or `--force`; `~` sorts before the release, [Versioning](release.md#versioning)), `root` part exists, slot found by `slot_dev` ([order](#slot-devices-and-repair-writes)), not mounted.
  2. `cur` := valid+confirmed; `other` := invalid.
  3. Stream HTTPS -> `xz -dc` -> `partclone.restore -C -s - -o <dev>`; sha256 of the compressed stream must match.
  4. `e2fsck -fy`; `tune2fs -U random -L ROOT_<X>`; `e2fsck -fn`; mount ro; `release-version` must equal the manifest `version` (same dpkg-form string, [Versioning](release.md#versioning)); `usr/lib/systemd/systemd` must exist.
  5. Raspberry: extract `bootfiles` into `<bootfs>/slot<other>/`; rewrite `cmdline.txt` (`root=LABEL=ROOT_<X>`, `unitotem.slot=<x>`).
  6. `prepare_overlays`: new uppers `etc/root/var.<other>`; whitelist import; copy `root.<cur>`; identity merge.
  7. `os.sync()`, then `other` := valid+prepared.
- **install-bundle FILE** (detached unit `unitotem-update-install-bundle`; `--foreground` inline; `--force` as in `fetch`): `fetch` with the release read from an uploaded bundle instead of the server. Everything of `check` and `fetch` applies unchanged (root-key signature of `keys.json`, `keys.json` `seq` rule, manifest signature, `min_updater`, layout, `not-newer`, sha256 and size of the parts, slot writing, progress, `last-result`, lock, `cancel`); a release whose `arch` differs from the device is refused (`arch-mismatch`, also for `fetch`). Reply `{"started": true, "unit": "unitotem-update-install-bundle"}`; on success the run ends with the `fetch` result `{"fetched": true, "version", "slot", "etc_imported"}`, then `apply` as usual.
  - Bundle: an uncompressed tar `unitotem-<version>-<arch>.update` (version in dpkg form). Members are flat regular files named `[A-Za-z0-9._+~-]{1,128}`: `manifest.json`, `manifest.json.sig`, `keys.json`, `keys.json.sig` and every `parts[].file` of the manifest, nothing else. Members are streamed from the tar (never extracted); a member larger than its manifest size plus 1 MiB (1 MiB for the four small ones) is refused. Built by `unitotem-release bundle` ([release.md](release.md#bundle)).
  - FILE must be a regular file (no symlink) directly inside `UPDATE_UPLOAD_DIR` (`/var/lib/unitotem-update/upload`, created 0700 root when missing; `status` reports it as `upload_dir`). It is opened with `O_NOFOLLOW`.
  - The file is deleted in every outcome (success, failure, cancel, busy), also when it is not a valid bundle, as long as it sits in the upload directory (a symlink there is removed, its target is not). A file outside the directory is never touched. Any `fetch`, `install-bundle` or `repair` start first removes files of the directory older than one day.
- **apply [--reboot|--stage]**: needs `other` valid+prepared; re-check label and read-only fsck; write `pending.json`; re-import whitelist and identity; arm one-shot trial (GRUB `next_entry=slot-<other>`; Pi `tryboot.txt` with `os_prefix=slot<other>/`). `--reboot`: `systemctl reboot` (Pi: `--reboot-argument=0 tryboot`). Pi without `--reboot`/`--stage`: `needs-reboot`.
- **boot-ok** (every boot):
  - Health gate first (`boot_guard`), on every boot except the trial of the pending slot: healthy clears the boot counter; unhealthy with a counter of 1 or more (not `unitotem.maintenance=1`) reboots; otherwise exit 2 without reboot. Details: [Boot counter](boot.md#boot-counter).
  - No pending: mark `cur` confirmed; a manual rollback armed for `cur` becomes `ok`; clear the failover guard; sync ESP `grub.cfg` and the recovery set ([below](#recovery-set-refresh)); if `UPDATE_AUTOREPAIR=1` start `repair` detached.
  - Pending for `cur` (trial): poll `UPDATE_HEALTH_URL` every 3 s until HTTP 200 or `UPDATE_HEALTH_TIMEOUT` s (monotonic). OK: `confirm_now` (saved default = `cur`, confirmed, pending removed, result ok), boot counter cleared, sync ESP `grub.cfg` and the recovery set. Timeout: `rolled-back/health-timeout`, plain reboot, exit 2.
  - Pending for the other slot (trial never returned): `rolled-back/trial-did-not-confirm`.
  - Staged pending on the other slot, no trial requested: no-op.
- **confirm**: `confirm_now` without the health wait, then the same ESP `grub.cfg` and recovery set syncs as `boot-ok`.
- **rollback [--reboot]**: needs `other` valid; default := other; pending removed; result `armed`; the next boot of the old slot turns it into `ok`.
- <a id="repair"></a>**repair**: if `other` fails `slot_sound`, copy `cur` over it (`partclone.extfs -c -F` into `clone_into_slot`, [write order](#slot-devices-and-repair-writes)), new UUID and label, `e2fsck -fy`, version check, Pi boot files cloned, overlays prepared. Under the lock, `RuntimeMaxSec=3600`.
  - Causes (the `cause` of the event, `last-result` and the progress): `first-boot` (no label and no filesystem signature: a blank ROOT_B of the layout), `unprepared` (the slot passes `slot_sound` but `slots.json` has no `valid` and `prepared` entry for it), and the `slot_sound` causes `label`, `fsck`, `mount`, `empty` (no `release-version` or `systemd`; on GRUB also `vmlinuz` and `initrd.img`), `bootfile:<name>` (Pi boot files). Error codes are unchanged. `slot_sound` itself is unchanged: `fetch` and `status` read it as before; only the repair decision adds the state check.
  - The ROOT_B that the first boot creates is blank (`storage-and-persistence.md#layout`). The repair starts detached with cause `first-boot`, event `repair: slot b (first-boot) <- copy of slot a (<version>)`, from two triggers (both need `UPDATE_AUTOREPAIR=1`):
    - `boot-ok` with no pending update, after the health gate. The gate waits up to `UPDATE_HEALTH_TIMEOUT` (180 s). A boot whose gate fails starts nothing: the repair waits for the next boot.
    - `unitotem-update-auto.timer`, every 10 min (first 10 min after boot), through `auto_repair_tick`. The tick runs before the policy check, so it also works with the policy `off`. It starts only for the causes `first-boot` and `unprepared`, only while the running system answers the health check, with no pending update, no operation running and no failed repair in the last hour. Damaged or half-fetched slots are left to the boot path.
    - Clone and verify take minutes; `status` shows the progress as `op` (`repair`, phase `write`, see [Progress](#progress)).
  - Interrupted clone: the copy clears the old identity first and writes the superblock with the label last, so a cut before that write leaves a blank partition (cause `first-boot`). Nothing is marked valid before the copy has verified. The next repair trigger starts the repair again, from the disk, until `slot_sound` passes. No marker file is kept.
  - A cut after the superblock write and before `prepare_overlays` leaves a slot that passes `slot_sound` but has no `valid` and `prepared` entry in `slots.json`: cause `unprepared`, so the next repair trigger clones again.
  - Update before the clone finishes (the same lock as the repair):
    - `fetch`, `apply` while the clone runs: `busy` (rc 12). `auto` reports `busy` and does nothing.
    - `rollback` before the clone: `no-rollback` (rc 13), since B holds no valid system yet.
    - `fetch` after an interrupted clone: no clone is needed first. It writes the whole of B (`partclone.restore -o DEV`), then the label and UUID, then verifies, like a fetch onto any slot.
- **failover** (initramfs): chosen root missing or failing the read-only check and the other slot sound: write guard `/boot-ota/unitotem-ota.failover` (`cur->other`), switch default (`saved_entry` / `os_prefix`), `reboot -f`. Refused while the guard exists. Cleared by the next plain boot.
- **Overlay and counter status**: `status` reports `overlay`, `volatile` and `boot_attempts` (see the Status JSON below and [boot.md](boot.md#boot-counter)).
- **Lock**: `/run/unitotem-update.lock` (flock); busy exits 12. The file is never unlinked: release closes the descriptor, so no waiter can lock a stale inode. Progress: `/run/unitotem-update.progress` (one JSON line, atomic rename).

### Payload

- `root.ext4.pc.xz` is a full-size slot filesystem: 5 GiB (`SLOT_BYTES` of `unitotem-release`, `ROOT_SLOT_SIZE` of `unitotem/common.sh`), whatever the size of ROOT_A in the build image.
- The build image holds ROOT_A shrunk to its minimum (partition = filesystem + 16 MiB). `build-ab` extracts it with `dd conv=sparse` and `truncate` to the exact partition length, runs `e2fsck -fp`, then grows the copy: `truncate` to the slot size, `resize2fs`, `e2fsck -fn` (must be clean). Only then it relabels (`ROOT_NEW`, new UUID) and streams it with `partclone.extfs | xz`.
- A ROOT_A already at the slot size is not grown. A filesystem larger than the slot is refused. `--slot-bytes N` sets another size (multiple of 1 MiB; tests use it).
- The updater needs no grow step: `partclone.restore` writes the payload into the slot, and the slot is the same size.
- Payload size is the used data (partclone skips free blocks), not the slot size. Measured, same 600 MiB tree on a 1.2 GB ROOT_A: grown 314 670 800 bytes, slot = partition 314 658 632 bytes. `build-ab` 13.5 s grown, 13.6 s without a grow (within noise). The grown temp file takes 602 MiB on disk before and after the grow (sparse). Temp space: the used data of ROOT_A plus the payload, not 5 GiB.
- Repair does not grow: `clone_into_slot` copies the running slot's full filesystem into the damaged slot, which has the same size.
- Tests: `tools/release/test_release_build.py` (shrunk ROOT_A, full 5 GiB ROOT_A, refusals, tree and `e2fsck` after restore), `tools/release/test_rpi_backend.py` (arm64 fixture shrunk; root restores to 5 GiB).

### Slot devices and repair writes

`slot_dev` (`unitotem-update`) resolves a slot, first match wins:

1. GPT PARTLABEL `ROOT_A` / `ROOT_B`.
2. One filesystem with the label.
3. Two or more with the label: on the disk of the running root, A is the lowest partition number and B the highest. No candidate on that disk: not found.
4. Neutral (`ROOT_NEW`) or blank label: the partition next to the other slot (B: +1, A: -1). Refused when it is the running root, labelled `DATA`, `FIRMWARE`, `EFI` or `BOOT`, or not ext4 or empty. A blank ROOT_B (no filesystem yet, first boot) is accepted.

Sysfs is `/sys/class/block`; `UNITOTEM_SYS_BLOCK` overrides it (tests). MBR disks (every Raspberry Pi whose table the deploy wrote) have no partition names, so rules 2 to 4 apply there.

Repair writes go through `clone_into_slot`:

- The first MiB of the target is zeroed first: the old identity is gone.
- `partclone.restore -C -s - -o -` streams the whole partition from block 0. Zero chunks are written only where the target is not already zero.
- The first MiB is held back. Its superblock is patched in memory with the target's label, `metadata_csum` recomputed (crc32c), and written last. Until that write the target has no filesystem; afterwards it never carries a foreign label. The UUID stays the source's until `e2fsck -fy` and then `tune2fs -U random -L ROOT_<X>` right after (tune2fs refuses a new UUID on a `metadata_csum` filesystem that was mounted after its last check, and `-f` does not bypass this: the copy carries the source's state).
- libblkid ignores a superblock whose checksum does not match, so a half-patched superblock is invisible.
- Fetch needs no such order: the release root carries the neutral label `ROOT_NEW` and its own UUID (`unitotem-release`), and `partclone.restore -o DEV` writes it to the slot directly.

Incident (reason for this write order): the repair wrote with `partclone.restore -o DEV`, and the partition carried `LABEL=ROOT_A` and the source's UUID from the first block until the final relabel (about 15 min on a Raspberry Pi 3 SD). A reboot or power cut in that window left two `ROOT_A` filesystems. `root=LABEL=ROOT_A` picked one at random; the half copy failed to boot, and each failed boot incremented the boot counter.

Measured: `partclone.restore -o -` writes strictly sequentially over the full device size, zero gaps included (1 GiB sparse filesystem: 2.4 s). `-o DEV` writes only up to the last used block and leaves old data in the tail.

Two labelled filesystems left by an interrupted repair heal at boot: the right one is picked and the other relabelled `ROOT_STALE` ([boot.md](boot.md#boot-decision-initramfs-both-backends)). The slot then fails `slot_sound` (label) and the automatic repair rebuilds it. Tests: [Tests](#tests).

### Recovery set refresh

`sync_boot_recovery` copies the running image's resident fallback set (`UPDATE_RECOVERY_DIR`, format and ownership in [boot.md](boot.md#recovery-set)) to the boot partition: `UPDATE_ESP_MOUNT/unitotem` on GRUB, `UPDATE_BOOTFS` on the Pi.

- **When**: after a confirmed boot only: plain `boot-ok`, `confirm`, and trial `boot-ok` after `confirm_now`. Never during the unconfirmed trial run. Both backends. Each call is wrapped: an error is logged (`boot recovery sync failed`) and never fails the confirm or the boot.
- **Level first**: the image level (manifest) against the level of the boot partition's `recovery.sha256` (0 when absent). Image level not higher: `noop`. Nothing is hashed or written (SD wear).
- **Verify the source**: every image file must match its manifest sha256; a mismatch gives `refused`, nothing is written.
- **Skip what is current**: boot partition files that already match the manifest are not copied. An interrupted run is therefore finished by the next confirmed boot.
- **Space**: bytes to copy plus 1 MiB must be free on the boot partition (`statvfs`), else `refused` (`boot partition needs N bytes free`). Old files are untouched.
- **Write** (under read-write remount): stray `*.new` files are removed; each file to copy goes to `<name>.new`, is fsynced, read back and verified; renames follow in the order kernel, initrd, dtbs; `os.sync()`; `recovery.sha256.new` is written, verified and renamed last. Any error removes the `.new` files and gives `failed`; old files stay.
- **Record**: `recovery-sync.json` in `UPDATE_STATE_DIR`, `{result, from, to, detail, time}`. `result` is `ok`, `noop`, `refused` or `failed`; `from` is the boot partition level, `to` the image level. An unchanged `noop` is not rewritten (SD wear); every written record logs `boot recovery <result> F->T: <detail>`.
- **Status**: `unitotem-update --json status` carries the record as `boot_recovery` (`null` before the first run).

Power cut and downgrade:

- Cut before the first rename: the old set is intact; the next run removes the stray `.new` files.
- Cut between two renames (milliseconds apart): kernel and initrd of different builds on the boot partition. `recovery.sha256` still holds the old level, so the next confirmed boot repeats the run, skips the file already equal, and finishes.
- Residual window: a fallback entered inside that window boots a kernel with the initrd of another build (modules may not match; the network driver may fail to load) until the next confirmed boot. A FAT cannot rename two files atomically, and the fallback does not repair the set itself.
- The normal slot never reads these files, so no normal boot is blocked (see [boot.md](boot.md#recovery-set)).
- Downgrade and rollback: the level is compared with the running image only. An older image has an equal or lower level, so a rollback never lowers the boot partition's set.

### Progress

`/run/unitotem-update.progress` holds one JSON line, replaced by atomic rename at each step. `status` returns it as `op.progress` while the operation holds the lock.

Keys:
- `op`: `fetch` or `repair` (an `install-bundle` run reports `fetch`).
- `phase`: `check`, `write`, `verify`, `arm`, `done`. A fetch ends in phase `arm`, state `done`.
- `state`: `running`, `done`, `failed`, `cancelled`.
- `percent`: integer 0-100, never decreases within one operation.
- `bytes`, `total`, `eta_s`: write phase only. `eta_s` is null until a rate exists.
- `error`, `error_code`: `failed` only. `cancelled` carries neither.
- `version`: final report.
- `cause`: repair only, the repair cause ([Causes](#repair)). Absent in the check phase and in a failure before the cause is known.

Operations that write a slot and publish progress: `fetch`; `repair` (manual `repair --force`, `repair --auto` from `boot-ok` and from the auto tick, the first-boot clone of ROOT_B). `apply`, `rollback` and `confirm` write no slot and publish no progress.

Phases and percent:

| op | check | write | verify | arm | done |
|---|---|---|---|---|---|
| fetch | 0 | 0-95: `bytes` = compressed asset bytes downloaded, `total` = asset size | 96 | 98 | 100 (`arm`, `done`) |
| repair | 0 | 2-90: `bytes` = bytes of the target partition written, zero runs included, `total` = partition size | 92 | 97 | 100 (`done`, `done`) |

A failure keeps the phase where it stopped, with `state` `failed`. When the lock is released the operation disappears from `status`; the progress file stays in `/run` as a hint and is gone after a reboot.

### Automatic policy (`auto`)

- Modes: `off` (default), `download`, `stage`, `reboot`, `scheduled` (reboots once a day inside `AUTO_WINDOW_S` = 3600 s after `time`, default 04:00).
- Never during an operation or a running trial; 10 min settle after boot; asks the server at most every 6 h; backoff 1 h to 24 h on errors; layout migration never automatic. An armed update re-merges `/etc` and accounts on every tick.

## Interfaces

`unitotem-update [--json] COMMAND`:

| Command | Options | Effect |
|---|---|---|
| `status` | | State, slots, trial, rollback, op, last result, auto |
| `check` | | `available`, `version`, `size`, `needs_layout_migration` |
| `fetch` | `--foreground`, `--force`, `--accept-changes` (ignored) | Write the inactive slot |
| `install-bundle FILE` | `--foreground`, `--force` | `fetch` from an uploaded bundle |
| `apply` | `--reboot`, `--stage` | Arm trial |
| `confirm` | | Promote running trial |
| `boot-ok` | | Called by the boot-ok service |
| `rollback` | `--reboot` | Default := other slot |
| `repair` | `--foreground`, `--auto`, `--force` | Rebuild other slot from running one |
| `cancel` | | SIGTERM to the lock holder; other slot invalidated |
| `policy` | `--set-mode off\|download\|stage\|reboot\|scheduled`, `--time HH:MM` | Read/set `auto.json` |
| `auto` | `--now` | One policy tick |
| `reboot` | | Reboot; into the staged update if any |

Exit codes: 0 ok / update available; 10 nothing to do; 12 operation running; 13 no rollback; 2 failed (incl. cancelled, health-timeout); 127 command missing. 11 is reserved, never returned.

Config `/etc/unitotem/update.conf` (`key=value`; env `UNITOTEM_<KEY>` overrides; `UNITOTEM_UPDATE_CONF` = other file):

| Key | Default |
|---|---|
| `UPDATE_BASE_URL` | project GitHub repository |
| `UPDATE_CHANNEL` | `stable` (only value accepted) |
| `UPDATE_KEYS_DIR` | `/usr/share/unitotem/update-keys` |
| `UPDATE_STATE_DIR` | `/mnt/data/unitotem/update` |
| `UPDATE_VERSION_FILE` | `/usr/share/unitotem/release-version` |
| `UPDATE_GRUBENV` | `/boot/efi/unitotem-grub/grub/grubenv` |
| `UPDATE_ESP_MOUNT` / `UPDATE_BOOTFS` | `/boot/efi` / `/boot/firmware` |
| `UPDATE_BACKEND` | empty = detect (`grub`/`rpi`) |
| `UPDATE_DT_BOOTLOADER` | `/proc/device-tree/chosen/bootloader` |
| `UPDATE_UPLOAD_DIR` | `/var/lib/unitotem-update/upload` (where `install-bundle` accepts its file) |
| `UPDATE_ARCH` | empty = from the machine type (`amd64`, `arm64`); compared with the manifest `arch` |
| `UPDATE_HEALTH_URL` | `https://localhost/health` (empty = no gate) |
| `UPDATE_HEALTH_CA` | `/etc/ssl/unitotem.pem` (the manager's certificate, the health check's only trust anchor) |
| `UPDATE_HEALTH_TIMEOUT` | `180` |
| `UPDATE_OVERLAY_STATUS` | `/run/unitotem-overlay.status` (initramfs overlay outcome, read by `status`) |
| `UPDATE_AUTOREPAIR` | `1` |
| `UPDATE_ESP_GRUBCFG` | `/usr/share/unitotem/esp-grub.cfg` |
| `UPDATE_RECOVERY_DIR` | `/usr/share/unitotem/recovery` (image's fallback set; [Recovery set refresh](#recovery-set-refresh)) |
| `UPDATE_DATA` | `/mnt/data` |
| `UPDATE_CRASHPOINT`, `UPDATE_REBOOT_CMD` | test hooks |

State files (`UPDATE_STATE_DIR`): `slots.json`, `pending.json` (`slot, from, from_version, version, armed_at, staged?, trial_requested?`), `last-result.json` (`op, result, error_code, at`), `recovery-sync.json` (`result, from, to, detail, time`), `auto.json`, `auto-state.json`, `keys-seq.json`, `preserve.list`, `identity-base/`, `identity-merge.json`, `events.log`.

Status JSON: `layout, ab, current_version, slot, other_slot, other_version, trial, pending_confirm, rollback_available, op{pid,progress}, last_result, armed, staged, auto{policy,state}, identity_merge, default_slot, base_url, upload_dir, boot_recovery, overlay, volatile, boot_attempts`. `overlay` is the first line of the overlay status file or null; `volatile` is true for `volatile:*`; `boot_attempts` is the boot counter (`null` without the file).

Progress JSON: keys and phases in [Progress](#progress).

Error codes: `not-ab`, `backend-unsupported`, `busy`, `network`, `command-failed`, `channel-unsupported`, `no-root-key`, `bad-keys-signature`, `keys-rollback`, `bad-manifest-signature`, `updater-too-old`, `layout-mismatch`, `not-newer`, `no-root-part`, `no-slot-device`, `slot-mounted`, `arch-mismatch`, `bad-bundle` (not a tar, member not allowed, missing or not listed in the manifest), `bundle-path` (FILE outside the upload directory, missing, not a regular file or a symlink), `write-failed`, `bad-checksum`, `version-mismatch`, `bad-image`, `slot-not-verified`, `nothing-fetched`, `needs-reboot`, `nothing-to-confirm`, `no-rollback`, `health-timeout`, `cancelled`, `bootfs-rw`, `bootfiles-failed`, `bad-bootfiles`, `no-bootfiles-part`, `no-cmdline`, `bad-copy`, `bad-mode`, `bad-time`. Auto states: `check-failed`, `fetch-failed`, `needs-manual`.

Release artifacts (`<base>/releases/latest/download/`): `keys.json`(+`.sig`) signed by the root key; `manifest.json`(+`.sig`) signed by a key in `keys.json` (Ed25519, `openssl pkeyutl -verify -rawin`). Manifest: `{schema:1, version, channel, arch, layout:2, min_updater, built, parts:[{file, role: root|bootfiles, size, sha256}]}`; root part `root.ext4.pc.xz`; Pi `bootfiles.tar.xz`; `sha256` covers the compressed file. Details: `release.md`.

Boot interfaces:

- Cmdline: `root=LABEL=ROOT_A|ROOT_B unitotem.slot=a|b`; recovery `unitotem.ota=recover|1`.
- GRUB ids: `slot-a` (0), `slot-b` (1), `slot-a-recover` (2), `slot-b-recover` (3), `ota-recovery` (4). grubenv: `saved_entry`, `next_entry` (one-shot), `unitotem_video`.
- Pi: `config.txt` `os_prefix=slota/|slotb/`; `tryboot.txt`; `<bootfs>/slot{a,b}/` (`kernel8.img`, `initramfs8`, `cmdline.txt`).
- Transient units: `unitotem-update-fetch`, `unitotem-update-install-bundle`, `unitotem-update-repair` (Nice=19, idle IO).

## Rules and gotchas

- Slots are found by GPT PARTLABEL; on MBR, where partitions have no names, by filesystem label. Duplicate and neutral-label rules: [Slot devices and repair writes](#slot-devices-and-repair-writes). A copy interrupted by a power cut has the neutral label.
- Two filesystems with a slot label on one disk are a repair interrupted by a reboot: boot picks one and relabels the other `ROOT_STALE` ([boot.md](boot.md#boot-decision-initramfs-both-backends)).
- Never write a mounted slot.
- Flags are written only after `os.sync()`; `apply` re-runs fsck and label check. Interrupted operations are repeated, not resumed.
- The running slot is always the rollback target; `repair` copies it over the other slot.
- Overlay uppers are per slot; never delete the other slot's upper.
- `DATA/unitotem/persist/` is shared by both slots: keep it backward compatible by one version.
- GRUB `next_entry` is one-shot: a crash during trial lands on `saved_entry`. Confirm writes `saved_entry`.
- GRUB clears `next_entry` on any boot: a staged update starts at the next reboot of any kind. On Pi it starts only through `unitotem-update reboot` (tryboot flag).
- The health gate in `boot-ok` is what makes rollback work: without it a release with a broken manager would be confirmed. It runs on every boot; the boot counter turns repeated failures into the OTA fallback.
- State writes fsync the file, then the state directory, before any flag is written. Progress lives in `/run` and is gone after a reboot: read the outcome from `status` / `last-result.json`.
- The device uses only `<base>/releases/latest/download/`, never `api.github.com`. Key and manifest signatures are verified before anything is written to a slot (a bare hash only detects corruption).
- GRUB `fallback` lists entry numbers only. Reordering entries requires updating `set fallback` in `grub-ab-entries`.
- ESP `grub.cfg` is replaced only from a confirmed boot, only when the image's `# unitotem-grub-level` is higher, and only if it contains `--id slot-a`, `--id slot-b`, `--id ota-recovery`. Raise the level to push a bootloader change.
- Pi: tryboot is honoured only on a reboot with the tryboot flag; a plain reboot or power cut boots the old slot and a staged update stays armed. Boards without the EEPROM bootloader: `backend-unsupported`.
- Pi has no RTC: deadlines use the monotonic clock.
- `UPDATE_HEALTH_URL` is verified against `UPDATE_HEALTH_CA` (the manager's own self-signed certificate, `/etc/ssl/unitotem.pem`); no hostname check. A missing CA file counts as unhealthy. Images without a 3.x manager set the URL empty.
- Failover runs at most once per failure.
- An update changes only the slot directory, the ESP `grub.cfg` and the boot partition's recovery set (the last two after a confirmed boot, when the shipped level is higher); Pi EEPROM/firmware and PC shim/GRUB binaries are never touched.
- `fetch --accept-changes` is accepted and ignored.
- Manager restarts do not interrupt fetch or repair (transient units).
- Power-cut model: `kill -9` drops un-submitted guest writes only.

## Load during an update

`fetch` (and `repair`) write the image to the inactive slot through `xz -dc | partclone.restore`, as a transient unit with `Nice=19` and the idle I/O class. `Nice` and the I/O class do not reach the kernel's write-back of the page cache, so on a slow disk the writes alone fill the card and the manager's reads wait. Measured on a Raspberry Pi 4 (8 GB, SD card, `fetch --force` of a 580 MB asset, 175-195 s, sampled every second with a web and an SSH probe from another host every 2 s; `tools/update-load-test.sh`, `tools/update-load-analyze.py`):

| Run | Web probes timing out (15 s) | Web worst / p90 | SSH worst | Dirty pages |
|---|---|---|---|---|
| Unchanged (`mq-deadline`, ratios 10/20) | 5 of 54 | 15 s | 0.23 s | up to 830 MB |
| Dirty pages capped (16/64 MiB) | 6 of 31 | 15 s | 0.22 s | below 65 MB |
| `bfq` and capped dirty pages | 0 of 138 | 6.6 s / 0.21 s | 0.26 s | below 65 MB |
| The same set by the updater, `xz -T1` | 0 of 127 | 2.6 s / 0.42 s | 0.23 s | below 65 MB |

- CPU is not the cause: `xz -dc` alone, at `Nice=19` on all four cores for 33 s, left the web at 0.07 s worst.
- The SD card is: writes at 15-22 MB/s keep it busy (`iowait` 25-50 %), and a direct 4 KiB read took up to 6 s during the unchanged run.
- `io_friendly` (`unitotem-update`) applies, for the time of the write: the I/O scheduler `bfq` on the disk, `vm.dirty_bytes` 64 MiB and `vm.dirty_background_bytes` 16 MiB; `xz` runs with one thread. Only disks named `mmcblk*` and `sd*` are touched; NVMe and virtual disks keep their settings. The duration of the update does not change.
- The values to restore are kept in `/run/unitotem-update-io.json`; the next run puts back what a killed run left, and a reboot resets everything.
- The kernel keeps either a ratio or a byte value per limit: writing one form zeroes the other, and `dirty_bytes` cannot be written back to 0 while the ratios are 0 (`EINVAL`). The form that was active is restored (`dirty_ratio` before `dirty_background_ratio`). A first version restored the bytes and left the Pi capped: only the run on the real kernel showed it.
- A failure to tune is logged (`update I/O tuning skipped`) and never stops the update. Events: `update I/O: <disk> scheduler bfq, dirty pages capped at 64 MiB` and `settings restored`.

## Tests

Host (repo root, no device): `python3 -B tools/release/test_auto.py` (49 checks: automatic policy, repair tick), `python3 -B tools/release/test_repair.py` (99 checks: repair decision, causes, progress), `test_identity_merge.py`, `test_boot_orientation.py`, `test_io_friendly.py`, `test_release_build.py` (no root; sparse 5 GiB files), `test_rpi_backend.py` (needs mtools, e2fsprogs; served by `tools/release/fake-github.py`).

Slot devices and repair writes: `python3 -B tools/release/test_repair.py` (99 checks, includes `clone_into_slot` on a file and `slot_dev` with fake sysfs), `bash tools/release/test_slot_pick.sh` (44 checks, engine `slot_pick`), `bash tools/release/test_slot_dup.sh` (privileged Docker, 548 checks: duplicate labels and interrupted writes, GPT and DOS, `metadata_csum` on and off). Details: [testing.md](testing.md).

Image: `unitotem/verify-image.sh` (boot-ok, auto timer, failover, grub.cfg). QEMU power-cut and loopback harnesses: `testing.md`.
- The update keeps the `video=` options of the slot `cmdline.txt` files (a connector forced for a board without a monitor or with a capture card): measured on a Pi 3 and a Pi 4 on 2026-12-08, byte-identical after the update. The Pi firmware extras are image-owned: `/usr/share/unitotem/config-extra.txt`, read by `ota-engine.sh` when it writes the trial and fallback configs; the update never rewrites an installed `config.txt` except `os_prefix`; a legacy `/etc/unitotem/config-extra.txt` is ignored and never imported (`LEGACY_IMAGE_FILES` in `unitotem-update`, removed from the new slot after the import).
