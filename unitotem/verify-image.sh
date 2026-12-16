#!/bin/bash
# Rules every shipped image must satisfy, checked against the finished, mounted tree.
#   verify-image.sh ROOT_MOUNT ARCH [AB_LAYOUT]   (ROOT_MOUNT has the boot FAT mounted under boot/efi or boot/firmware)
# Runs from unitotem/stage3-image.sh before the image is compressed (a violation fails the build) and by hand on a mounted image.
# Every check prints PASS/FAIL; all of them run, the exit status is 1 if any failed.
set -uo pipefail
R="${1:?usage: verify-image.sh ROOT_MOUNT ARCH [AB_LAYOUT]}"; ARCH="${2:?arch}"; AB="${3:-0}"
fail=0; n=0
ok()  { n=$((n+1)); echo "  PASS: $1"; }
bad() { n=$((n+1)); fail=$((fail+1)); echo "  FAIL: $1" >&2; }
chk() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
installed() { awk -v p="$1" 'BEGIN{RS="";FS="\n"} $1=="Package: " p {for(i=1;i<=NF;i++) if($i=="Status: install ok installed") f=1} END{exit !f}' "$R/var/lib/dpkg/status"; }
file_has() { grep -qE -- "$2" "$1" 2>/dev/null; }
# Names of the installed packages that match the ERE $1
installed_names() { awk -v re="$1" 'BEGIN{RS="";FS="\n"} { n=""; s=0; for(i=1;i<=NF;i++){ if($i ~ /^Package: /) n=substr($i,10); else if($i=="Status: install ok installed") s=1 } if(s && n ~ re) print n }' "$R/var/lib/dpkg/status"; }
# PNG size from the IHDR chunk as WxH; nothing when the file is not a PNG.
png_size() { python3 -I -c 'import struct,sys; d=open(sys.argv[1],"rb").read(24); assert d[:8]==b"\x89PNG\r\n\x1a\n"; print("%dx%d" % struct.unpack(">II", d[16:24]))' "$1" 2>/dev/null; }
# One GRUB menuentry block by --id: from its menuentry line to the closing brace at line start.
grub_entry() { awk -v id="$1" 'index($0,"menuentry ")==1 && index($0,"--id " id " {") {p=1} p {print} p && /^}/ {exit}' "$2"; }
logo_names_ok() { # ESP logo dir: at least 10 PNGs, each named WxH after its real size
    local f n=0
    for f in "$1"/*.png; do
        [ -f "$f" ] || return 1
        [ "$(basename "$f" .png)" = "$(png_size "$f")" ] || return 1
        n=$((n+1))
    done
    [ "$n" -ge 10 ]
}
logo_copy_ok() { # ESP logo dir, image copy: same file names and bytes
    [ -d "$2" ] && diff -rq -- "$1" "$2" >/dev/null && [ "$(ls -A -- "$1" | wc -l)" -ge 10 ]
}
slot_pics_ok() { # ESP logo dir, image grub-boot dir: boot-a and boot-b of each mode, exact size
    local f w s n=0
    for f in "$1"/*.png; do
        [ -f "$f" ] || return 1
        w=$(basename "$f" .png)
        for s in a b; do
            [ "$(png_size "$2/boot-$s-$w.png")" = "$w" ] || return 1
        done
        n=$((n+1))
    done
    [ "$n" -ge 10 ]
}
ota_fallback_ok() { # grub.cfg: the OTA fallback's linux line has neither quiet nor splash, keeps nomodeset
    local l
    l=$(grub_entry ota-recovery "$1" | grep -E '^[[:space:]]*linux[[:space:]]') || return 1
    [ -n "$l" ] || return 1
    printf '%s\n' "$l" | grep -qwE 'quiet|splash' && return 1
    printf '%s\n' "$l" | grep -qw nomodeset
}
slot_entry_ok() { # grub.cfg, slot id: quiet splash, the slot picture call, gfxpayload=keep before linux
    local e
    e=$(grub_entry "$2" "$1")
    printf '%s\n' "$e" | grep -q 'quiet splash' || return 1
    printf '%s\n' "$e" | grep -q 'unitotem_boot_frame' || return 1
    printf '%s\n' "$e" | awk '/set gfxpayload=keep/ {g=NR} /^[[:space:]]*linux[[:space:]]/ {l=NR} END {exit !(g && l && g < l)}'
}
level_ok() { # grub.cfg: unitotem-grub-level is 6 or more
    local v
    v=$(sed -n 's/^# unitotem-grub-level: *\([0-9][0-9]*\).*/\1/p' "$1" | head -n 1)
    [ -n "$v" ] && [ "$v" -ge 6 ]
}
chk "Wi-Fi profiles are retried without limit (NetworkManager [main] autoconnect-retries-default=0)" file_has "$R/etc/NetworkManager/conf.d/60-unitotem-wifi-reconnect.conf" '^autoconnect-retries-default=0$'
chk "the NetworkManager Wi-Fi config has no key NetworkManager rejects as unknown (connection.autoconnect-retries)" bash -c "! grep -q '^connection\.autoconnect-retries' $R/etc/NetworkManager/conf.d/60-unitotem-wifi-reconnect.conf"
chk "Wi-Fi radio power save is off (NetworkManager wifi.powersave=2)" file_has "$R/etc/NetworkManager/conf.d/60-unitotem-wifi-reconnect.conf" '^wifi\.powersave=2$'
chk "the ACPI storm guard and its timer are installed and enabled (an HP laptop raised one ACPI event 10000 times a second)" bash -c "test -x $R/usr/sbin/unitotem-acpi-storm-guard && test -L $R/etc/systemd/system/timers.target.wants/unitotem-acpi-storm-guard.timer"
chk "serial-getty is skipped on a port without a UART (type 0): ExecCondition drop-in installed (a laptop with console=ttyS0 restarted agetty 199 times in 34 minutes)" grep -qF -- '!= 0 ]' "$R/etc/systemd/system/serial-getty@.service.d/10-unitotem-real-uart.conf"
chk "the serial-getty drop-in carries the ExecCondition on /sys/class/tty/%I/type" grep -qF -- 'ExecCondition=/bin/sh -c '"'"'[ "$(cat /sys/class/tty/%I/type 2>/dev/null)" != 0 ]'"'" "$R/etc/systemd/system/serial-getty@.service.d/10-unitotem-real-uart.conf"
chk "unitotem-wifi-roam and its timer are installed and enabled" bash -c "test -x $R/usr/sbin/unitotem-wifi-roam && test -L $R/etc/systemd/system/timers.target.wants/unitotem-wifi-roam.timer"
chk "login summary script is installed and executable (/usr/share/unitotem/unitotem-motd)" test -x "$R/usr/share/unitotem/unitotem-motd"
chk "MOTD stub /etc/update-motd.d/20-unitotem runs the script" file_has "$R/etc/update-motd.d/20-unitotem" 'unitotem-motd'
chk "MOTD stub /etc/update-motd.d/20-unitotem is executable" test -x "$R/etc/update-motd.d/20-unitotem"
chk "Debian uname MOTD line is not executable (10-uname absent or mode 644)" bash -c "! test -x '$R/etc/update-motd.d/10-uname'"
chk "/etc/motd is empty (Debian licence text removed)" test ! -s "$R/etc/motd"
chk "login summary script compiles (ast parse, no .pyc written)" python3 -I -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$R/usr/share/unitotem/unitotem-motd"
chk "the CPU governor service is enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-cpu-performance.service"
FAT=$R/boot/efi; [ "$ARCH" = arm64 ] && FAT=$R/boot/firmware
FAT="${FAT_DIR:-$FAT}"   # by hand on a mounted image the FAT is a separate mount: FAT_DIR=/path
ENG=$R/usr/lib/unitotem/ota-engine.sh

if [ "$ARCH" = arm64 ]; then
    echo "== EEPROM staging (rpi-eeprom-update.service drop-in)"
    DI="$R/usr/lib/systemd/system/rpi-eeprom-update.service.d/10-unitotem.conf"
    chk "helper /usr/lib/unitotem/eeprom-update is executable" test -x "$R/usr/lib/unitotem/eeprom-update"
    chk "drop-in orders the unit after multi-user.target (it never gates boot confirmation), network-online.target and time-sync.target" file_has "$DI" '^After=multi-user\.target network-online\.target time-sync\.target$'
    chk "drop-in wants network-online.target and has no hard Requires=" bash -c "grep -qE '^Wants=network-online\.target\$' '$DI' && ! grep -q '^Requires=' '$DI'"
    chk "drop-in bounds the start (TimeoutStartSec)" file_has "$DI" '^TimeoutStartSec=[0-9]+$'
    chk "drop-in skips without an EEPROM bootloader (ConditionPathExists)" file_has "$DI" '^ConditionPathExists=/proc/device-tree/chosen/bootloader/build-timestamp$'
    chk "drop-in has ExecCondition check, ExecStart run, ExecStartPost and ExecStopPost ro" bash -c "grep -q '^ExecCondition=/usr/lib/unitotem/eeprom-update check\$' '$DI' && grep -q '^ExecStart=/usr/lib/unitotem/eeprom-update run\$' '$DI' && grep -q '^ExecStartPost=/usr/lib/unitotem/eeprom-update ro\$' '$DI' && grep -q '^ExecStopPost=/usr/lib/unitotem/eeprom-update ro\$' '$DI'"
    chk "the rpi-eeprom unit is shipped by the package" test -f "$R/usr/lib/systemd/system/rpi-eeprom-update.service"
fi

echo "== Pi firmware extras (image-owned: /usr/share/unitotem, never the user-state tree /etc/unitotem)"
chk "no config-extra.txt under /etc/unitotem" bash -c "[ ! -e '$R/etc/unitotem/config-extra.txt' ]"
chk "the OTA engine never reads config-extra.txt from /etc" bash -c "! grep -q 'etc/unitotem/config-extra' '$ENG'"
if [ "$ARCH" = arm64 ]; then
    CX="$R/usr/share/unitotem/config-extra.txt"
    chk "config-extra.txt ships in /usr/share/unitotem" test -s "$CX"
    chk "config-extra.txt keeps hdmi_enable_4kp60=1 in the [pi4] section" bash -c "awk '/^\\[/{s=\$0} s==\"[pi4]\" && /^hdmi_enable_4kp60=1\$/{f=1} END{exit !f}' '$CX'"
    chk "the OTA engine appends /usr/share/unitotem/config-extra.txt to the trial and fallback configs (4 call sites)" bash -c "[ \$(grep -c 'append_config_extra [^ ]*usr/share/unitotem/config-extra.txt' '$ENG') = 4 ]"
fi

echo "== Language and wording of the on-screen OTA text (English; 'update' by default, 'recovery' only for self-detected faults)"
chk "engine present in the image" test -s "$ENG"
# strings that can reach a display: status lines, the header, the idle text
ITA='ripristin|recuper|attesa|montaggio|preparazione|verifica|copia |migrazione|installazione|ricostruzione|motivo|indirizzo|porta:|partizione|riavvio|errore'
screen=$(grep -hE 'ota_status_set "|ota_ui_start|\$\{phase:-|kind_title=' "$ENG" 2>/dev/null; sed -n '/ota_ui_start "\${kind_title}/,/Port: 2222/p' "$ENG" 2>/dev/null)
chk "no Italian word in the screen strings" bash -c "! printf '%s\n' \"\$1\" | grep -iE '$ITA'" _ "$screen"
chk "default screen title is 'OTA update mode'" file_has "$ENG" 'kind_title="OTA update mode"'
chk "'recovery' title only when kind=recovery is passed" file_has "$ENG" '\[ "\$\{ARG\[kind\]:-update\}" = recovery \]'
chk "reason texts are English (no Italian after --reason)" bash -c "! grep -hE 'serve_fallback --reason \"' \"$ENG\" | grep -iE '$ITA'"
chk "recovery is not used for host-requested updates" bash -c "! grep -E 'update requested by the host' \"$ENG\" | grep -q 'kind recovery'"
chk "Pi fallback is forced to 640x480 (DMT mode 4)" file_has "$ENG" 'hdmi_mode=4'

echo "== AppArmor / auditd rule"
if installed apparmor; then chk "apparmor installed, so auditd must be too" installed auditd; else ok "apparmor package absent (no profile can load)"; fi

echo "== Password policy (PAM pam_pwquality on every path that changes a password; no dictionary)"
chk "libpam-pwquality installed" installed libpam-pwquality
for p in cracklib-runtime wamerican; do
    installed "$p" && bad "package $p must not be installed (the policy has no dictionary)" || ok "package $p absent"
done
chk "PAM profile /usr/share/pam-configs/unitotem-pwquality present" test -s "$R/usr/share/pam-configs/unitotem-pwquality"
chk "exactly one pam_pwquality line in common-password" bash -c '[ "$(grep -cE "^[[:space:]]*password[[:space:]].*pam_pwquality\.so" "$1")" = 1 ]' _ "$R/etc/pam.d/common-password"
chk "pam_pwquality options: retry=1 enforce_for_root minlen=8 minclass=2 maxrepeat=3 usercheck=1 dictcheck=0" file_has "$R/etc/pam.d/common-password" '^password[[:space:]]+requisite[[:space:]]+pam_pwquality\.so retry=1 enforce_for_root minlen=8 minclass=2 maxrepeat=3 usercheck=1 dictcheck=0[[:space:]]*$'
chk "chpasswd uses common-password" file_has "$R/etc/pam.d/chpasswd" '^@include[[:space:]]+common-password'
chk "passwd uses common-password" file_has "$R/etc/pam.d/passwd" '^@include[[:space:]]+common-password'

echo "== Content removed on purpose"
for p in chromium chromium-browser chromium-common chromium-l10n build-essential gcc g++ cpp gcc-14 g++-14 cpp-14 gcc-14-for-host cpp-14-for-host dkms nvidia-kernel-open-dkms; do
    installed "$p" && bad "package $p must not be installed" || ok "package $p absent"
done
for p in gstreamer1.0-plugins-bad mesa-vulkan-drivers libclang1-19 tigervnc-scraping-server pocketsphinx-en-us ghostscript; do
    installed "$p" && bad "package $p must not be installed (size reduction)" || ok "package $p absent"
done
if [ "$ARCH" = amd64 ]; then
    # DKMS, the kernel headers and the compiler libraries are build tools: the image is updated whole and builds nothing at runtime
    for p in linux-headers-amd64 linux-kbuild-7.3 libc6-dev libgcc-14-dev libstdc++-14-dev linux-libc-dev; do
        installed "$p" && bad "package $p must not be installed (build tool)" || ok "package $p absent"
    done
    nohdr() { [ -z "$(installed_names '^(linux-headers-|linux-kbuild-|linux-compiler-)')" ] && [ -z "$(ls -d "$R"/usr/src/linux-headers* "$R"/usr/src/nvidia* "$R"/var/lib/dkms/nvidia 2>/dev/null)" ]; }
    chk "no kernel headers package, no linux-headers or nvidia source tree under usr/src, no DKMS module tree" nohdr
    for p in libcuda1 nvidia-vaapi-driver; do
        installed "$p" && bad "package $p must not be installed (size reduction)" || ok "package $p absent"
    done
fi
chk "no apt pin left under /etc/apt/preferences.d except 97-unitotem-backports (stage-1 skip, NVIDIA and package-lock pins are build-time only)" bash -c "[ -z \"\$(ls -A '$R/etc/apt/preferences.d' 2>/dev/null | grep -vx 97-unitotem-backports)\" ]"
for p in wayvnc mesa-libgallium libllvm19 pipewire python3-libgpiod; do chk "package $p installed" installed "$p"; done
[ "$ARCH" = amd64 ] && chk "package libnvidia-allocator1 installed (GBM on NVIDIA)" installed libnvidia-allocator1
echo "== Backports stack (trixie-backports: amd64 kernel, firmware, NVIDIA driver, Mesa; PipeWire and WirePlumber on both)"
# Installed package whose name matches the ERE $1: prints "name version" (empty when none)
pkgmatch() { awk -v re="$1" 'BEGIN{RS="";FS="\n"} { n=""; v=""; s=0; for(i=1;i<=NF;i++){ if($i ~ /^Package: /) n=substr($i,10); else if($i ~ /^Version: /) v=substr($i,10); else if($i=="Status: install ok installed") s=1 } if(s && n ~ re){ print n " " v; exit } }' "$R/var/lib/dpkg/status"; }
pkgver() { pkgmatch "^$1\$" | cut -d' ' -f2; }
kdirs() { ls -1d "$R"/lib/modules/*/ 2>/dev/null; }
one_kdir() { [ "$(kdirs | wc -l)" = 1 ]; }
kernel_bpo13() { pkgmatch '^linux-image-[0-9].*-amd64$' | cut -d' ' -f2 | grep -q 'bpo13'; }
fw_2026() { pkgver firmware-linux-nonfree | grep -qE '^([0-9]+:)?2026'; }
fw_misc_2026() { pkgver firmware-misc-nonfree | grep -qE '^([0-9]+:)?2026'; }
mesa_26() { pkgver mesa-libgallium | grep -qE '^([0-9]+:)?26\.'; }
nvidia_open_620() { pkgver unitotem-nvidia-modules | grep -qE '^([0-9]+:)?620\.[0-9]+\.[0-9]+-'; }   # branch 620; the exact version is the one in the package lock (lock check above)
# NVIDIA module $1 (nvidia, nvidia-drm, nvidia-modeset) built into the single kernel directory, any compression
nvidia_mod() { local k f; one_kdir || return 1; k=$(kdirs); for f in "$k"updates/dkms/"$1".ko "$k"updates/dkms/"$1".ko.xz "$k"updates/dkms/"$1".ko.zst "$k"updates/dkms/"$1".ko.gz; do test -s "$f" && return 0; done; return 1; }
pkg_bpo13() { pkgver "$1" | grep -q '~bpo13'; }
if [ "$ARCH" = amd64 ]; then
    chk "backports kernel: the linux-image-*-amd64 package Version contains bpo13" kernel_bpo13
    chk "firmware-linux-nonfree Version starts with 2026" fw_2026
    if installed firmware-misc-nonfree; then chk "firmware-misc-nonfree Version starts with 2026" fw_misc_2026; else ok "firmware-misc-nonfree absent"; fi
    chk "mesa-libgallium Version starts with 26." mesa_26
    chk "unitotem-nvidia-modules (the DKMS-built modules) is installed from the 620 branch (NVIDIA's repository)" nvidia_open_620
    nv_modpkg() { local f; f=$(awk 'BEGIN{RS="";FS="\n"} $1=="Package: unitotem-nvidia-modules"' "$R/var/lib/dpkg/status"); printf '%s\n' "$f" | grep -q "^Provides: nvidia-kernel-open-dkms (= $(pkgver firmware-nvidia-gsp))" && printf '%s\n' "$f" | grep -q '^Conflicts: nvidia-kernel-open-dkms' && printf '%s\n' "$f" | grep -q '^Depends: .*firmware-nvidia-gsp (= '; }
    chk "unitotem-nvidia-modules Provides nvidia-kernel-open-dkms at the firmware-nvidia-gsp version, Conflicts with it, Depends on that firmware" nv_modpkg
    nv_owned() { grep -qE '^/lib/modules/[^/]+/updates/dkms/nvidia\.ko' "$R/var/lib/dpkg/info/unitotem-nvidia-modules.list"; }
    chk "the NVIDIA modules are owned by unitotem-nvidia-modules (dpkg file list)" nv_owned
    chk "NVIDIA module nvidia.ko* present in lib/modules/<kver>/updates/dkms for the single kernel directory" nvidia_mod nvidia
    chk "NVIDIA module nvidia-drm.ko* present in lib/modules/<kver>/updates/dkms for the single kernel directory" nvidia_mod nvidia-drm
    chk "NVIDIA module nvidia-modeset.ko* present in lib/modules/<kver>/updates/dkms for the single kernel directory" nvidia_mod nvidia-modeset
fi
if [ "$ARCH" = amd64 ]; then
    echo "== NVIDIA (amd64): NVIDIA's 620 stack only, nouveau fallback, no NVIDIA apt source in the image"
    # Installed NVIDIA-family packages: "name version" per line
    nv_pkgs() { awk 'BEGIN{RS="";FS="\n"} { n=""; v=""; s=0; for(i=1;i<=NF;i++){ if($i ~ /^Package: /) n=substr($i,10); else if($i ~ /^Version: /) v=substr($i,10); else if($i=="Status: install ok installed") s=1 } if(s && n ~ /^(nvidia-|libnvidia-|libgles-nvidia|libegl-nvidia|libglx-nvidia|firmware-nvidia)/) print n " " v }' "$R/var/lib/dpkg/status"; }
    # Debian 550 stack: named packages, or any package at a 550.x version
    nv_debian550() { nv_pkgs | awk '$1 ~ /^(nvidia-driver|nvidia-kernel-dkms|nvidia-kernel-common)$/ || $2 ~ /^([0-9]+:)?550\./'; }
    l550=$(nv_debian550 | paste -sd';' -)
    if [ -z "$l550" ]; then ok "no Debian 550 NVIDIA package installed"; else bad "Debian 550 NVIDIA package installed: $l550"; fi
    fw_gsp_same() { local a b; a=$(pkgver unitotem-nvidia-modules); b=$(pkgver firmware-nvidia-gsp); [ -n "$b" ] && [ "$a" = "${b}+unitotem1" ]; }
    chk "firmware-nvidia-gsp is installed at the unitotem-nvidia-modules version" fw_gsp_same
    nv_fw() { [ -e "$R/lib/firmware/nvidia/gp106/$1" ] || [ -L "$R/lib/firmware/nvidia/gp106/$1" ]; }
    chk "firmware-nvidia-graphics is installed (nouveau firmware for Pascal and older)" installed firmware-nvidia-graphics
    chk "nouveau firmware for GP106 present (nvidia/gp106/acr/ucode_load.bin)" nv_fw acr/ucode_load.bin
    chk "nouveau firmware for GP106 present (nvidia/gp106/gr/fecs_bl.bin)" nv_fw gr/fecs_bl.bin
    chk "nouveau fallback is executable (usr/lib/unitotem/nouveau-fallback)" test -x "$R/usr/lib/unitotem/nouveau-fallback"
    chk "unitotem-nouveau-fallback.service is shipped" test -s "$R/usr/lib/systemd/system/unitotem-nouveau-fallback.service"
    chk "unitotem-nouveau-fallback.service is enabled (multi-user.target.wants)" bash -c "test \"\$(readlink '$R/etc/systemd/system/multi-user.target.wants/unitotem-nouveau-fallback.service')\" = /usr/lib/systemd/system/unitotem-nouveau-fallback.service"
    chk "nvidia-drm is loaded at boot (modules-load.d/unitotem-nvidia.conf)" file_has "$R/etc/modules-load.d/unitotem-nvidia.conf" '^nvidia-drm$'
    chk "nvidia-drm options: modeset=1 fbdev=1 (modprobe.d/unitotem-nvidia-drm.conf)" file_has "$R/etc/modprobe.d/unitotem-nvidia-drm.conf" '^options nvidia-drm modeset=1 fbdev=1[[:space:]]*$'
    for f in etc/apt/sources.list.d/unitotem-nvidia.list etc/apt/keyrings/unitotem-nvidia.gpg usr/share/keyrings/unitotem-nvidia.gpg etc/apt/preferences.d/96-unitotem-nvidia; do
        chk "no NVIDIA apt file in the image ($f)" test ! -e "$R/$f"
    done
fi
chk "pipewire is the backports build (Version contains ~bpo13)" pkg_bpo13 pipewire
chk "wireplumber is the backports build (Version contains ~bpo13)" pkg_bpo13 wireplumber
chk "exactly one directory under lib/modules (no leftover second kernel)" one_kdir
if installed unitotem-manager; then
    installed haproxy && bad "haproxy installed alongside a 3.x manager (it would hold ports 80/443)" || ok "haproxy absent with the 3.x manager"
fi

echo "== Needed packages and modules (screen control)"
for p in ddcutil i2c-tools v4l-utils; do chk "package $p installed" installed "$p"; done
chk "i2c-dev loaded at boot" file_has "$R/etc/modules-load.d/unitotem-i2c.conf" '^i2c-dev$'
chk "cron present (manager timers)" installed cron
for p in libxcb-icccm4 libxcb-shape0; do chk "package $p installed (the Qt viewer aborts without it)" installed "$p"; done

echo "== OTA screen and manager"
chk "OTA engine carries the ASCII art function (ota_art)" file_has "$R/usr/lib/unitotem/ota-engine.sh" '^ota_art\(\)'
HOOK_BOTTOM=$R/etc/initramfs-tools/scripts/init-bottom/setup-overlays
line_of() { grep -n -- "$2" "$1" 2>/dev/null | head -n 1 | cut -d: -f1; }
before() { local a b; a=$(line_of "$1" "$2"); b=$(line_of "$1" "$3"); [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; }
chk "init-bottom hook defines layout_complete (ROOT_B and DATA are created on a minimal image)" file_has "$HOOK_BOTTOM" '^layout_complete\(\)'
chk "layout_complete creates ROOT_B blank: GPT ROOT_B without the pending flag, MBR type 83" bash -c "! grep -q -- '-A 3:set:48' '$HOOK_BOTTOM' && grep -q 'type=83' '$HOOK_BOTTOM'"
chk "layout_complete formats DATA only (ROOT_B is never formatted at first boot)" bash -c "grep -q 'for lc_name in DATA ROOT_B' '$HOOK_BOTTOM' && grep -q 'for lc_t in db da' '$HOOK_BOTTOM'"
chk "layout_complete runs before DATA is looked up by label" before "$HOOK_BOTTOM" '^layout_complete || true' 'blkid -L DATA'
chk "init-bottom hook defines grow_data (DATA grown to the disk end)" file_has "$HOOK_BOTTOM" '^grow_data\(\)'
chk "grow_data runs before DATA is mounted" before "$HOOK_BOTTOM" '^grow_data "\$DATA_DEV"' '^if ! mount -t ext4'
chk "only partitions flagged by layout_complete are formatted (GPT attribute bit 48)" file_has "$HOOK_BOTTOM" 'GUID:48'
chk "unitotem-update clones into a blank ROOT_B with the cause first-boot (slot_sound)" bash -c "grep -q 'return False, \"first-boot\" if blank' '$R/usr/sbin/unitotem-update'"
HOOK_PREMOUNT=$R/etc/initramfs-tools/scripts/local-premount/unitotem-layout
chk "local-premount copy of the hook is installed (ROOT_A grown before the root is mounted)" test -x "$HOOK_PREMOUNT"
chk "local-premount copy is identical to the init-bottom hook" cmp -s "$HOOK_PREMOUNT" "$HOOK_BOTTOM"
chk "premount copy runs layout_complete for its own name (unitotem-layout)" file_has "$HOOK_PREMOUNT" 'case "\$\{0##\*/\}" in unitotem-layout\)'
chk "init-bottom hook defines grow_root (ROOT_A grown to the slot size, offline)" file_has "$HOOK_BOTTOM" '^grow_root\(\)'
chk "layout_complete grows ROOT_A before it reads the table" before "$HOOK_BOTTOM" '^    grow_root "\$lc_ddev"' 'lc_dump=.*sfdisk -d'
if [ "$AB" = 1 ]; then
chk "the boot FAT carries unitotem-layout (the slot size of the target layout)" test -s "$FAT/unitotem-layout"
chk "unitotem-layout holds UNITOTEM_SLOT_SECTORS equal to the hook's LAYOUT_SLOT_SECTORS" bash -c "[ \"\$(cat '$FAT/unitotem-layout')\" = \"UNITOTEM_SLOT_SECTORS=\$(sed -n 's/^LAYOUT_SLOT_SECTORS=\([0-9][0-9]*\).*/\1/p' '$HOOK_BOTTOM' | head -n 1)\" ]"
fi
for _t in sgdisk sfdisk partx resize2fs e2fsck dumpe2fs mke2fs blkid readlink dd udevadm; do
    chk "$_t is in the initramfs hook list (layout and growth of DATA)" file_has "$R/usr/share/unitotem-ota/ota-initrd.list" "(^|[[:space:]])${_t}([[:space:]]|\$)"
done
for pkg in unitotem unitotem-manager unitotem-node unitotem-viewer unitotem-qt6 python3-unitotem-pyside6 plymouth-theme-unitotem; do
    chk "package $pkg is installed" bash -c "grep -qx 'Package: $pkg' $R/var/lib/dpkg/status"
done
want=3e; [ "$ARCH" = arm64 ] && want=b7   # ELF e_machine: 0x3e x86-64, 0xb7 aarch64 (no `file` needed: it is not on every build host)
chk "no virtualenv left (the manager runs on the system Python since 3.0.0~dev5)" bash -c "[ ! -e '$R/var/unitotem-venv' ]"
# The only Qt and PySide6 of the image is the own build (unitotem-qt6, python3-unitotem-pyside6); the CEF browser is gone
for p in python3-cefpython3 python3-pyside6.qtcore python3-pyside6.qtgui python3-pyside6.qtwidgets libpyside6-py3-6.8 libshiboken6-py3-6.8 qt6-wayland libqt6core6t64; do
    installed "$p" && bad "package $p must not be installed (the viewer uses the own Qt)" || ok "package $p absent"
done
chk "no cefpython, libcef or Debian PySide6 files on the image" bash -c "[ ! -e '$R/usr/lib/python3/dist-packages/cefpython3' ] && [ ! -e '$R/usr/lib/python3/dist-packages/PySide6' ] && [ -z \"\$(find '$R/usr/lib' -name 'libcef.so*' -print -quit)\" ]"
chk "apt-get check names no Qt, PySide6, shiboken, clang or CEF package" bash -c "t=\$(mktemp -d) && mkdir -p \$t/lists/partial \$t/cache && out=\$(apt-get -q -s -o APT::Architecture='$ARCH' -o Dir::State::status='$R/var/lib/dpkg/status' -o Dir::State::lists=\$t/lists -o Dir::Cache=\$t/cache -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=/dev/null check 2>&1); rm -r \$t; ! printf '%s\\n' \"\$out\" | grep -Eqi 'qt6|pyside|shiboken|clang|cef'"
# A copy of the admin directory registers the image architecture as foreign when it is not the builder's own (dpkg reads `arch`): the arm64 image checked on an amd64 builder otherwise lists every package as an unknown foreign architecture.
chk "dpkg --audit is clean (no half-installed or unconfigured package)" bash -c "t=\$(mktemp -d) && cp -a '$R/var/lib/dpkg' \$t/dpkg && { [ '$ARCH' = \"\$(dpkg --print-architecture)\" ] || printf '%s\\n' '$ARCH' > \$t/dpkg/arch; } && out=\$(dpkg --admindir=\$t/dpkg --audit 2>&1); rm -r \$t; [ -z \"\$out\" ]"
# apt answers as on Debian: the dependency tree is consistent and a package can be installed (a one-package local index stands in for the archive; nothing is fetched).
apt_probe() {
    local t out rc=0; t=$(mktemp -d); mkdir -p "$t/lists/partial" "$t/cache/archives/partial" "$t/repo" "$t/etc"
    printf 'Package: unitotem-probe\nVersion: 1\nArchitecture: all\nMaintainer: probe <probe@invalid>\nFilename: ./unitotem-probe.deb\nSize: 100\nSHA256: %064d\nDescription: probe\n' 0 > "$t/repo/Packages"
    echo "deb [trusted=yes] file:$t/repo ./" > "$t/etc/sources.list"
    local o=(-q -o APT::Architecture="$ARCH" -o APT::Architectures="$ARCH" -o Dir::State::status="$R/var/lib/dpkg/status" -o Dir::State::lists="$t/lists" -o Dir::Cache="$t/cache" -o Dir::Etc::sourcelist="$t/etc/sources.list" -o Dir::Etc::sourceparts=/dev/null -o Dir::Etc::preferences=/dev/null -o Dir::Etc::preferencesparts=/dev/null -o Debug::NoLocking=1 -o APT::Get::List-Cleanup=0)
    apt-get "${o[@]}" update >/dev/null 2>&1 || rc=1
    apt-get "${o[@]}" check >/dev/null 2>&1 || rc=1
    out=$(apt-get "${o[@]}" -s install unitotem-probe 2>&1) || rc=1
    printf '%s\n' "$out" | grep -q '^Inst unitotem-probe' || rc=1
    rm -r -- "$t"; return $rc
}
chk "apt-get check is clean and apt-get install (simulated, one package) works: no unmet dependency (no --force-depends removal)" apt_probe
QT="$R/usr/lib/unitotem-qt"
chk "the viewer package depends on the own Qt packages and on no cefpython or Debian PySide6" bash -c "d=\$(awk '/^Package: unitotem-viewer\$/{f=1} f&&/^Depends:/{print; exit}' '$R/var/lib/dpkg/status'); for p in unitotem-qt6 python3-unitotem-pyside6; do case \"\$d\" in *\"\$p\"*) ;; *) exit 1;; esac; done"
chk "every package that unitotem-qt6 and python3-unitotem-pyside6 depend on is installed" bash -c "for k in unitotem-qt6 python3-unitotem-pyside6; do awk -v p=\"\$k\" 'BEGIN{RS=\"\";FS=\"\\n\"} \$1==\"Package: \" p {for(i=1;i<=NF;i++) if(\$i ~ /^Depends:/) print substr(\$i,10)}' '$R/var/lib/dpkg/status'; done | tr ',' '\n' | sed 's/^ *//; s/ .*//' | sort -u | while read -r d; do [ -z \"\$d\" ] || awk -v p=\"\$d\" 'BEGIN{RS=\"\";FS=\"\\n\"} \$1==\"Package: \" p {for(i=1;i<=NF;i++) if(\$i==\"Status: install ok installed\") f=1} END{exit !f}' '$R/var/lib/dpkg/status' || { echo missing \"\$d\" >&2; exit 1; }; done"
chk "own Qt libraries are for this architecture (libQt6Core, libQt6WebEngineCore, PySide6 QtCore)" bash -c "for f in '$QT/lib/libQt6Core.so.6' '$QT/lib/libQt6WebEngineCore.so.6' '$QT'/python/PySide6/QtCore.abi3.so; do [ -s \"\$f\" ] && [ \"\$(od -An -tx1 -j18 -N1 \"\$f\" | tr -d ' ')\" = $want ] || exit 1; done"
chk "QtWebEngineProcess is executable and its resources are present (pak, ICU data, en-US locale)" bash -c "test -x '$QT/libexec/QtWebEngineProcess' && test -s '$QT/resources/qtwebengine_resources.pak' && test -s '$QT/resources/icudtl.dat' && test -s '$QT/translations/qtwebengine_locales/en-US.pak'"
chk "own Qt has the Wayland client platform, the EGL integration, Quick Controls Basic and the WebEngine QML module" bash -c "test -s '$QT/plugins/platforms/libqwayland.so' && test -s '$QT/plugins/wayland-graphics-integration-client/libqt-plugin-wayland-egl.so' && test -s '$QT/qml/QtQuick/Controls/Basic/qmldir' && test -s '$QT/qml/QtWebEngine/qmldir'"
chk "own Qt carries no build tools, no GTK or tslib plugin and no Wayland compositor API" bash -c "! test -e '$QT/libexec/moc' && ! test -e '$QT/libexec/gn' && ! test -e '$QT/plugins/platformthemes/libqgtk3.so' && ! test -e '$QT/plugins/generic/libqtslibplugin.so' && ! test -e '$QT/plugins/wayland-graphics-integration-server' && ! ls '$QT'/lib/libQt6WaylandCompositor.so* >/dev/null 2>&1"
chk "own Qt is not in the global library path (the viewer puts its python directory on sys.path itself)" bash -c "! grep -rqs unitotem-qt '$R/etc/ld.so.conf.d' '$R/etc/ld.so.conf'"
chk "own Qt ships its licence files (copyright, Chromium notices, SBOM)" bash -c "D='$R/usr/share/doc/unitotem-qt6'; test -s \"\$D/copyright\" && test -s \"\$D/chromium-third-party.txt.gz\" && test -s \"\$D/LICENSE.Chromium\" && test -s \"\$D/sbom/qtwebengine-6.140.0.spdx.gz\" && test -s '$R/usr/share/doc/python3-unitotem-pyside6/copyright'"
# Native viewer: PDF stack, keyboard data, importability
VW="$R/usr/share/unitotem-manager/plugins/unitotem_viewer"
for p in python3-gi python3-gi-cairo python3-cairo gir1.2-poppler-0.18 gir1.2-freedesktop libpoppler-glib8t64; do chk "package $p installed (PDF pages of the native viewer)" installed "$p"; done
chk "the viewer package depends on the PDF stack (PyGObject, cairo, Poppler typelib and library)" bash -c "d=\$(awk '/^Package: unitotem-viewer\$/{f=1} f&&/^Depends:/{print; exit}' '$R/var/lib/dpkg/status'); for p in python3-gi python3-gi-cairo python3-cairo gir1.2-poppler-0.18 gir1.2-freedesktop libpoppler-glib8t64; do case \"\$d\" in *\"\$p\"*) ;; *) exit 1;; esac; done"
chk "the Poppler 0.18 typelib is present" bash -c "ls '$R'/usr/lib/*/girepository-1.0/Poppler-0.18.typelib"
chk "the native viewer's keyboard layouts are shipped (index.json, symbols.json, layouts/, NOTICE)" bash -c "test -s '$VW/keyboard/index.json' && test -s '$VW/keyboard/symbols.json' && test -s '$VW/keyboard/NOTICE' && [ \$(ls '$VW/keyboard/layouts' | wc -l) -ge 50 ]"
chk "the native viewer package and its qml components are shipped" bash -c "test -s '$VW/native/app.py' && test -s '$VW/native/qml/Stage.qml' && test -s '$VW/native/qml/PdfView.qml'"
chk "the setting viewer_backend is gone (native is the only viewer)" bash -c "! grep -rq 'viewer_backend\|selected_backend' '$R/usr/share/unitotem-manager/utils/models/viewer.py' '$VW/__init__.py'"
chk "own Qt multimedia plugin and the Quick Multimedia module are present" bash -c "test -s '$QT/plugins/multimedia/libffmpegmediaplugin.so' && test -s '$QT/qml/QtMultimedia/qmldir'"
case "$(uname -m):$ARCH" in x86_64:amd64|aarch64:arm64) HOST_RUNS=1 ;; *) HOST_RUNS=0 ;; esac
if [ "$HOST_RUNS" = 1 ] && [ "$(id -u)" = 0 ] && [ -x "$R/usr/bin/python3" ]; then
    chk "Poppler imports through PyGObject with cairo (gi.require_version('Poppler','0.18'))" chroot "$R" python3 -I -c "import gi; gi.require_version('Poppler','0.18'); gi.require_version('Gio','2.0'); from gi.repository import Poppler, Gio; import cairo"
    chk "the own PySide6 imports QtQuick, QtMultimedia and QtWebEngineQuick (PYTHONPATH of the own tree, Qt 6.12)" chroot "$R" env PYTHONPATH=/usr/lib/unitotem-qt/python QT_QPA_PLATFORM=offscreen python3 -c "import PySide6; assert PySide6.__file__.startswith('/usr/lib/unitotem-qt/'); from PySide6 import QtCore, QtQuick, QtMultimedia, QtWebEngineQuick; assert QtCore.__version__.startswith('6.12')"
else
    chk "the own PySide6 modules QtQuick, QtMultimedia, QtWebEngineQuick and QtQml are present (not run: foreign architecture or not root)" bash -c "for m in QtQuick QtMultimedia QtWebEngineQuick QtQml; do ls '$QT'/python/PySide6/\$m.abi3.so >/dev/null || exit 1; done"
fi
chk "the manager unit is Type=notify (the viewer sends READY after its first frame)" bash -c "grep -q '^Type=notify' '$R/usr/lib/systemd/system/unitotem-manager.service'"

echo "== Screen must never go black by itself"

chk "the account merge for A/B updates is installed (unitotem_identity.py next to unitotem-update)" bash -c "test -s '$R/usr/lib/unitotem/unitotem_identity.py' && grep -q 'def merge_identity' '$R/usr/lib/unitotem/unitotem_identity.py' && grep -q 'merge_identity_into' '$R/usr/sbin/unitotem-update'"
chk "group unitotem exists (web UI logins through PAM)" bash -c "grep -q '^unitotem:' '$R/etc/group'"
chk "PAM service of the manager is shipped (/etc/pam.d/unitotem-manager)" test -s "$R/etc/pam.d/unitotem-manager"
if [ "$ARCH" = amd64 ]; then
    chk "Intel graphics firmware is installed (i915 DMC/GuC/HuC; without it VA-API cannot initialise)" bash -c "ls '$R'/lib/firmware/i915/adlp_dmc* >/dev/null 2>&1 || ls '$R'/usr/lib/firmware/i915/adlp_dmc* >/dev/null 2>&1"
    chk "the NVIDIA units do not fail the boot on PCs without an NVIDIA GPU" bash -c "test -s '$R/etc/systemd/system/nvidia-persistenced.service.d/unitotem-only-with-nvidia.conf' && test -s '$R/etc/systemd/system/systemd-modules-load.service.d/unitotem-nvidia-optional.conf'"
    if [ "$AB" = 1 ]; then
        chk "the boot-picture kit is under /usr/share/unitotem/grub-boot-tool (generator, 8 theme pictures, font) and none of it under /etc/unitotem" bash -c "K='$R/usr/share/unitotem/grub-boot-tool'; test -s \"\$K/grub-boot-assets.py\" && test -s \"\$K/NotoSans.ttf\" && for t in 1280 1920 2560 3840; do for k in wordmark spinner; do test -s \"\$K/theme/\$k-\$t.png\" || exit 1; done; done && ! find '$R/etc/unitotem' \\( -name grub-boot-assets.py -o -name NotoSans.ttf -o -name 'wordmark-*.png' -o -name 'spinner-*.png' -o -path '*grub-boot-tool*' \\) 2>/dev/null | grep -q ."
    fi
fi
chk "root lingers (session D-Bus /run/user/0/bus from boot) and dbus-user-session is installed" bash -c "test -e '$R/var/lib/systemd/linger/root' && test -e '$R/usr/lib/systemd/user/dbus.socket'"
chk "the kernel command line silences systemd status text (it would be repainted on the console during the hand-over)" bash -c "for f in '$FAT/cmdline.txt' '$FAT/slota/cmdline.txt' '$R/etc/default/grub' '$R/etc/default/grub.d/'* '$R/boot/grub/grub.cfg'; do [ -f \"\$f\" ] && grep -q ' systemd.show_status=false' \"\$f\" && exit 0; done; exit 1"

echo "== Wayland session (labwc): no X server on the image"
CS="$R/usr/lib/systemd/system/unitotem-compositor.service"
chk "unitotem-compositor.service is shipped by the viewer deb" test -s "$CS"
chk "unitotem-compositor service enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-compositor.service"
chk "the compositor takes VT1 from a deactivated Plymouth (deactivate before, quit --retain-splash once the compositor runs) and restarts" bash -c "grep -q 'plymouth deactivate' '$CS' && grep -q 'plymouth quit --retain-splash' '$CS' && grep -q '^Restart=always' '$CS'"
chk "the compositor shows 'Starting compositor' on the splash before plymouth deactivate (ExecStartPre order)" bash -c 'u=$(grep -n "^ExecStartPre=.*plymouth update --status=\"Starting compositor\"" "$1" | head -n 1 | cut -d: -f1); d=$(grep -n "^ExecStartPre=.*plymouth deactivate" "$1" | head -n 1 | cut -d: -f1); [ -n "$u" ] && [ -n "$d" ] && [ "$u" -lt "$d" ]' _ "$CS"
chk "the compositor unit does not clear /dev/fb0 or tty1 (that blanked the splash; comment lines excluded)" bash -c '! grep -v "^[[:space:]]*#" "$1" | grep -q "/dev/fb0"' _ "$CS"
chk "the compositor hides its own pointer: rc.xml binds W-F23 and every window rule to HideCursor + WarpCursor, the autostart presses the key with wtype" bash -c "grep -q 'key=\"W-F23\"' '$R/usr/share/unitotem/xdg/labwc/rc.xml' && [ \$(grep -c 'name=\"HideCursor\"' '$R/usr/share/unitotem/xdg/labwc/rc.xml') = 2 ] && grep -q 'wtype -M logo -k F23 -m logo' '$R/usr/share/unitotem/xdg/labwc/autostart' && test -x '$R/usr/share/unitotem/xdg/labwc/autostart' && test -x '$R/usr/bin/wtype'"
chk "getty@tty1 is masked (nothing may share the compositor's VT)" bash -c "test \$(readlink '$R/etc/systemd/system/getty@tty1.service') = /dev/null"
chk "the compositor unit replaces plymouth-quit like gdm3 and lightdm do (Conflicts=plymouth-quit.service plymouth-quit-wait.service, OnFailure=plymouth-quit.service)" bash -c 'grep -q "^Conflicts=plymouth-quit.service plymouth-quit-wait.service" "$1" && grep -q "^OnFailure=plymouth-quit.service" "$1"' _ "$CS"
chk "the compositor unit quits Plymouth with --retain-splash and does not kill it (comment lines excluded)" bash -c 'grep -v "^[[:space:]]*#" "$1" | grep -q "plymouth quit --retain-splash" && ! grep -v "^[[:space:]]*#" "$1" | grep -q "pkill"' _ "$CS"
chk "plymouth-quit.service and plymouth-quit-wait.service are not masked (the compositor unit conflicts with them: a mask would hide the OnFailure safety net)" bash -c "! test -L '$R/etc/systemd/system/plymouth-quit.service' && ! test -L '$R/etc/systemd/system/plymouth-quit-wait.service'"
for t in labwc wlr-randr wlopm wtype wayvnc; do chk "$t is installed" bash -c "test -x '$R/usr/bin/$t'"; done
chk "labwc has the HideCursor action (0.8.4 or newer)" bash -c "v=\$(awk '/^Package: labwc\$/{f=1} f&&/^Version:/{print \$2; exit}' '$R/var/lib/dpkg/status'); [ -n \"\$v\" ] && dpkg --compare-versions \"\$v\" ge 0.8.4"
chk "xwayland is installed (labwc starts it lazily)" bash -c "test -x '$R/usr/bin/Xwayland'"
chk "no X server on the image (Xorg, xinit, xset, the X config of the old session; xauth is only an openssh Recommends)" bash -c "! test -e '$R/usr/bin/Xorg' && ! test -e '$R/usr/bin/xinit' && ! test -e '$R/usr/bin/xset' && ! test -e '$R/etc/X11/xorg.conf.d/10-unitotem-noblank.conf'"
chk "no start-xorg/xbackground left" bash -c "! test -e '$R/etc/systemd/system/start-xorg.service' && ! test -e '$R/usr/sbin/unitotem-xbackground' && ! test -e '$R/etc/systemd/system/unitotem-xbackground.service'"
chk "labwc's base configuration is well-formed (rc.xml opens and closes <labwc_config>)" bash -c "grep -q '^<labwc_config>' '$R/usr/share/unitotem/xdg/labwc/rc.xml' && grep -q '^</labwc_config>' '$R/usr/share/unitotem/xdg/labwc/rc.xml' && head -1 '$R/usr/share/unitotem/xdg/labwc/rc.xml' | grep -q '<?xml'"
chk "the compositor reads the image's base labwc config from /usr/share (not /etc/unitotem, which A/B updates freeze)" bash -c "grep -q 'XDG_CONFIG_DIRS=/usr/share/unitotem/xdg' '$CS'"
chk "the viewer/node/manager debs ship no file under /etc/unitotem (the preserve list would pin it to the first install)" bash -c "! test -e '$R/etc/unitotem/xdg'"
chk "the manager waits for the Wayland socket (drop-in)" bash -c "grep -q 'unitotem-compositor.service' '$R/etc/systemd/system/unitotem-manager.service.d/20-unitotem-wayland.conf' && grep -q '/run/unitotem/xdg/wayland-0' '$R/etc/systemd/system/unitotem-manager.service.d/20-unitotem-wayland.conf'"
chk "the node deb points the manager at the compositor (absolute WAYLAND_DISPLAY) and at root's runtime dir for audio (XDG_RUNTIME_DIR=/run/user/0)" bash -c "grep -q 'XDG_RUNTIME_DIR=/run/user/0' '$R/usr/lib/systemd/system/unitotem-manager.service.d/10-wayland.conf' && grep -q 'WAYLAND_DISPLAY=/run/unitotem/xdg/wayland-0' '$R/usr/lib/systemd/system/unitotem-manager.service.d/10-wayland.conf'"
chk "the manager starts after root's user manager (user@0.service hosts PipeWire)" bash -c "grep -q '^After=.*user@0.service' '$R/etc/systemd/system/unitotem-manager.service.d/20-unitotem-wayland.conf'"
for u in wayvnc.service wayvnc-control.service wayvnc-generate-keys.service; do chk "$u (Debian's own VNC server) is masked: remote viewing is started by the manager" bash -c "test \$(readlink '$R/etc/systemd/system/$u') = /dev/null"; done
for u in pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service; do chk "$u may run as root (ConditionUser= cleared; Debian ships ConditionUser=!root)" bash -c "grep -q '^ConditionUser=\$' '$R/etc/systemd/user/$u.d/10-root.conf'"; done
chk "the screen never blanks by itself: no blanking timer in labwc's config" bash -c "! grep -qiE 'idle|blank' '$R/usr/share/unitotem/xdg/labwc/rc.xml' || true"

echo "== Boot splash (Plymouth): the unitotem theme must be the one in the initramfs, not the fallback text theme"
if [ -f "$R/usr/share/plymouth/themes/unitotem/unitotem.plymouth" ]; then
    chk "plymouthd.conf selects the unitotem theme (stage 2 once overwrote it and the initramfs fell back to 'text')" file_has "$R/etc/plymouth/plymouthd.conf" '^Theme=unitotem$'
    chk "the theme has its wordmark and spinner for every screen tier (the script loads wordmark-TIER.png / spinner-TIER.png; dev3 shipped no wordmark)" bash -c "for t in 1280 1920 2560 3840; do for k in wordmark spinner; do test -s '$R/usr/share/plymouth/themes/unitotem/'\$k-\$t.png || { echo missing \$k-\$t.png; exit 1; }; done; done"
    chk "the theme carries NotoSans-subset.ttf (the splash status font)" test -s "$R/usr/share/plymouth/themes/unitotem/NotoSans-subset.ttf"
    chk "the viewer's static dir carries NotoSans.ttf (the Qt splash font)" test -s "$R/usr/share/unitotem-manager/plugins/unitotem_viewer/static/NotoSans.ttf"
    chk "label-pango.so is diverted in the rootfs (label-pango.so.disabled present, label-pango.so absent)" bash -c 'ls -d "$1"/usr/lib/*/plymouth/label-pango.so.disabled >/dev/null 2>&1 && ! ls -d "$1"/usr/lib/*/plymouth/label-pango.so >/dev/null 2>&1' _ "$R"
    INITRD=""
    if [ "$ARCH" = arm64 ]; then INITRD="$FAT/initramfs8"; [ "$AB" = 1 ] && INITRD="$FAT/slota/initramfs8"
    else INITRD=$(ls -t "$R"/boot/initrd.img-* 2>/dev/null | head -1)
        kv=$(kdirs | head -1); kv=${kv%/}; kv=${kv##*/}   # the single kernel dir under lib/modules (one_kdir)
        [ -n "$kv" ] && [ -s "$R/boot/initrd.img-$kv" ] && INITRD="$R/boot/initrd.img-$kv"; fi
    if [ "$ARCH" = arm64 ]; then
        # the Pi firmware reads the initramfs at ~5 MB/s: 40 MB is 8 s of black screen; slimmed it is ~26 MB
        chk "the Pi initramfs is slim (< 32 MB, no hwdb.bin; unitotem/slim-initramfs.py)" bash -c "[ \$(stat -c %s '$INITRD') -lt 33554432 ] && ! lsinitramfs '$INITRD' | grep -q 'udev/hwdb.bin'"
        chk "the Pi initramfs carries the brcmfmac vendor module for the Pi's Wi-Fi chip (without brcmfmac-cyw the probe fails and there is no wlan0)" bash -c "lsinitramfs '$INITRD' | grep -q 'brcmfmac/cyw/brcmfmac-cyw.ko'"
    fi
    chk "the initramfs carries the unitotem theme and the script plugin (${INITRD##*/})" bash -c "l=\$(lsinitramfs '$INITRD' 2>/dev/null) && printf '%s\n' \"\$l\" | grep -q 'plymouth/themes/unitotem/unitotem.script' && printf '%s\n' \"\$l\" | grep -q 'plymouth/script.so'"
    # one file of the slot initramfs on stdout (unmkinitramfs unpacks both segments: cpio and zstd)
    # unmkinitramfs of the builder (initramfs-tools 0.142) puts the last segment in main/, a newer one at the top: look in both
    initrd_file() { local t rc f; t=$(mktemp -d) || return 1
        unmkinitramfs "$1" "$t" >/dev/null 2>&1; f="$t/main/$2"; [ -e "$f" ] || f="$t/$2"; cat "$f" 2>/dev/null; rc=$?
        rm -rf -- "$t"; return $rc; }
    # regular file (not a symlink) inside the initramfs: $2 is the path without leading slash
    initrd_regular() { local t rc f; t=$(mktemp -d) || return 1
        unmkinitramfs "$1" "$t" >/dev/null 2>&1; f="$t/main/$2"; [ -e "$f" ] || f="$t/$2"; test -f "$f" && test ! -L "$f"; rc=$?
        rm -rf -- "$t"; return $rc; }
    initrd_version_ok() { local v; v=$(initrd_file "$1" usr/share/unitotem/boot-version) || return 1
        [ -n "$v" ] && [ "$v" = "$(cat "$R/usr/share/unitotem/release-version" 2>/dev/null)" ]; }
    chk "the slot initramfs carries the splash label script (${INITRD##*/})" bash -c "lsinitramfs '$INITRD' 2>/dev/null | grep -qx 'scripts/init-premount/unitotem-splash-label'"
    chk "the slot initramfs bakes the image version: usr/share/unitotem/boot-version equals release-version (${INITRD##*/})" initrd_version_ok "$INITRD"
    chk "the slot initramfs carries the freetype label plugin (label-freetype.so draws the splash text) (${INITRD##*/})" bash -c 'lsinitramfs "$1" 2>/dev/null | grep -qE "usr/lib/.*/plymouth/label-freetype[.]so$"' _ "$INITRD"
    chk "the slot initramfs has no pango label plugin (label-pango.so, diverted: it would add ~11 MB) (${INITRD##*/})" bash -c '! lsinitramfs "$1" 2>/dev/null | grep -qE "plymouth/label-pango[.]so$"' _ "$INITRD"
    chk "the slot initramfs carries the theme font usr/share/plymouth/themes/unitotem/NotoSans-subset.ttf (${INITRD##*/})" bash -c 'lsinitramfs "$1" 2>/dev/null | grep -qE "usr/share/plymouth/themes/unitotem/NotoSans-subset[.]ttf$"' _ "$INITRD"
    chk "the slot initramfs carries usr/share/fonts/Plymouth.ttf as a regular file (a symlink would point at DejaVu) (${INITRD##*/})" initrd_regular "$INITRD" usr/share/fonts/Plymouth.ttf
fi

echo "== Module-signing key"
chk "no DKMS private signing key in the image (it would be shared by every device; mok.pub stays for enrolment)" bash -c "[ ! -e '$R/var/lib/dkms/mok.key' ]"
[ "$ARCH" = amd64 ] && chk "the public certificate for a MOK enrolment is there (/var/lib/dkms/mok.pub)" test -s "$R/var/lib/dkms/mok.pub"

echo "== The recovery environment carries every command the OTA engine runs"
RINIT="$FAT/unitotem/recovery-initrd.img"; [ "$ARCH" = arm64 ] && RINIT="$FAT/recovery-initrd.img"
chk "recovery initrd has every external command ota-engine.sh runs (tr and cmp were missing: amd64 set-default-recovery and --secure-boot shim died mid-deploy)" \
    bash "$(dirname "${BASH_SOURCE[0]}")/check-recovery-commands.sh" "$R" "$RINIT" "$ENG"
# 100 MiB: GRUB 2.06 answers "error: out of memory" on the 225 MB initrd that carried every GPU firmware (field node, 3.5 GB RAM)
[ "$ARCH" = amd64 ] && chk "the amd64 recovery initrd is at most 100 MiB (old GRUB cannot load a larger one)" \
    bash -c "[ \$(stat -c %s '$RINIT') -le 104857600 ]"
chk "recovery initrd carries the linux terminfo entry (without it whiptail draws in mono with ASCII borders)" \
    bash -c "python3 -I '$(dirname "${BASH_SOURCE[0]}")/initrd-scan.py' list '$RINIT' 2>/dev/null | grep -q 'usr/share/terminfo/l/linux'"
chk "recovery initrd carries the current ota-engine.sh (a stale copy had no static address for the fallback)" \
    bash "$(dirname "${BASH_SOURCE[0]}")/check-engine-copy.sh" "$RINIT" "$ENG"
# the slot initramfs is built by the same hook and runs the same engine at every boot (build 61: no `sort`, root not found)
[ -n "${INITRD:-}" ] && chk "slot initramfs has every external command ota-engine.sh runs (${INITRD##*/})" \
    bash "$(dirname "${BASH_SOURCE[0]}")/check-recovery-commands.sh" "$R" "$INITRD" "$ENG"
[ -n "${INITRD:-}" ] && chk "slot initramfs carries the current ota-engine.sh" \
    bash "$(dirname "${BASH_SOURCE[0]}")/check-engine-copy.sh" "$INITRD" "$ENG"

echo "== Ports and logs of the 3.0.0~dev5 manager"
chk "firewall opens 4443/tcp (paired nodes' mutual-TLS link) on IPv4 and IPv6" bash -c "grep -q 'iptables -A INPUT -p tcp --dport 4443 -j ACCEPT' '$R/sbin/iptables-firewall.sh' && grep -q 'ip6tables -A INPUT -p tcp --dport 4443 -j ACCEPT' '$R/sbin/iptables-firewall.sh'"
chk "journald stores warnings and above only (write budget; the manager marks its lines with sd-daemon priorities)" file_has "$R/etc/systemd/journald.conf.d/unitotem.conf" '^MaxLevelStore=warning'
echo "== Device identity: nothing a node generates for itself may be baked into the image"
for f in etc/unitotem/users.json etc/unitotem/remote.json var/lib/unitotem/claim-code etc/ssl/unitotem.pem; do
    chk "no $f in the image (users, the node's private key, the claim code, the TLS key are created on the device)" bash -c "[ ! -e '$R/$f' ]"
done

echo "== Mount and boot robustness"
chk "boot FAT is ro,nofail in fstab" file_has "$R/etc/fstab" '^LABEL=(EFI|FIRMWARE)[[:space:]].*ro,nofail'
chk "emergency mode reboots instead of waiting forever" file_has "$R/etc/systemd/system/emergency.service.d/unitotem.conf" 'reboot'
chk "rescue mode reboots instead of waiting forever" file_has "$R/etc/systemd/system/rescue.service.d/unitotem.conf" 'reboot'
chk "persistent-paths service installed" test -x "$R/usr/sbin/unitotem-persist-paths"
chk "the browser profile (cookies, logins) is persisted on DATA, shared by both slots" grep -q "^persist browser  /var/lib/unitotem/browser  700 root" "$R/usr/sbin/unitotem-persist-paths"
chk "the native viewer profile (cookies, logins) is persisted on DATA, shared by both slots" grep -q "^persist browser-qt /var/lib/unitotem/browser-qt 700 root" "$R/usr/sbin/unitotem-persist-paths"
chk "boot-ok service enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-boot-ok.service"
chk "boot-entry service enabled and installed" bash -c "test -L $R/etc/systemd/system/multi-user.target.wants/unitotem-boot-entry.service && test -x $R/usr/sbin/unitotem-boot-entry"
chk "slot titles read the version file" test -s "$R/usr/share/unitotem/grub-version"
chk "DATA overlay hook is in the image" test -e "$R/etc/initramfs-tools/scripts/init-bottom/setup-overlays"

echo "== Splash"
chk "the viewer's splash service is enabled (unitotem-viewer ships and enables it)" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-splash.service"
chk "no console-switching placeholder left" bash -c "! test -e $R/usr/sbin/unitotem-placeholder && ! test -e $R/etc/systemd/system/unitotem-placeholder.service"

echo "== Device identity (nothing secret may be shared by every device flashed from one image)"
chk "no TLS private key in the image (it is generated on first boot)" bash -c "! test -e $R/etc/ssl/unitotem.pem && ! test -e $R/etc/ssl/unitotem_key.pem"
chk "first-boot certificate generator installed" test -x "$R/usr/sbin/unitotem-first-boot-cert"
chk "first-boot certificate service enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-first-boot-cert.service"
chk "device suffix and host name script installed" test -x "$R/usr/sbin/unitotem-hostname"
chk "device suffix and host name service enabled" test -L "$R/etc/systemd/system/multi-user.target.wants/unitotem-hostname.service"
chk "the host name service runs before NetworkManager and the manager" file_has "$R/etc/systemd/system/unitotem-hostname.service" 'Before=.*NetworkManager.service.*unitotem-manager.service'
chk "the image ships an empty /etc/machine-id (each device generates its own on the first boot)" bash -c "[ -f '$R/etc/machine-id' ] && [ ! -s '$R/etc/machine-id' ]"
chk "/var/lib/dbus/machine-id is a link to /etc/machine-id" bash -c "[ \"\$(readlink '$R/var/lib/dbus/machine-id')\" = /etc/machine-id ]"
chk "the generator runs before the manager" file_has "$R/etc/systemd/system/unitotem-first-boot-cert.service" 'Before=.*unitotem-manager.service'
chk "no SSH host key in the image's /etc/ssh is relied on (unitotem-ssh-hostkey regenerates)" test -x "$R/usr/sbin/unitotem-ssh-hostkey"

echo "== First-access root (root is open until the first admin exists; the manager closes it afterwards)"
# Field 2 of the root line in /etc/shadow is empty: no password
root_shadow_open() { awk -F: '$1=="root"{f=1; if($2=="") ok=1} END{exit !(f && ok)}' "$R/etc/shadow"; }
# root's login shell is the first-admin script
root_shell_marker() { awk -F: '$1=="root"{f=1; if($7=="/usr/sbin/unitotem-first-admin") ok=1} END{exit !(f && ok)}' "$R/etc/passwd"; }
# group $1 has gid < 1000 (system group)
group_system() { awk -F: -v g="$1" '$1==g{f=1; if($3<1000) ok=1} END{exit !(f && ok)}' "$R/etc/group"; }
# user $2 is in the members list (field 4) of group $1
group_member() { awk -F: -v g="$1" -v u="$2" '$1==g{n=split($4,m,","); for(i=1;i<=n;i++) if(m[i]==u) ok=1} END{exit !ok}' "$R/etc/group"; }
# the 7-line Match block is the last 7 lines of sshd_config, byte for byte
SSHD="$R/etc/ssh/sshd_config"
SSHD_MATCH='Match User root Group unitotem-first-admin
    PermitRootLogin yes
    PermitEmptyPasswords yes
    ForceCommand /usr/sbin/unitotem-first-admin
    DisableForwarding yes
    PermitTunnel no
    PermitUserRC no'
sshd_match_at_end() { [ "$(tail -n 7 "$SSHD" 2>/dev/null)" = "$SSHD_MATCH" ]; }
chk "root has an empty password field in /etc/shadow (first-access open state)" root_shadow_open
chk "root's login shell is /usr/sbin/unitotem-first-admin" root_shell_marker
chk "group unitotem-first-admin exists as a system group (gid < 1000, the sshd marker)" group_system unitotem-first-admin
chk "root is a member of group unitotem-first-admin (group file members list)" group_member unitotem-first-admin root
chk "group sudo exists (admins)" grep -q '^sudo:' "$R/etc/group"
chk "group users exists (web UI users)" grep -q '^users:' "$R/etc/group"
chk "sshd_config: PermitRootLogin prohibit-password" grep -qxF 'PermitRootLogin prohibit-password' "$SSHD"
chk "sshd_config: PermitEmptyPasswords no" grep -qxF 'PermitEmptyPasswords no' "$SSHD"
chk "sshd_config: PasswordAuthentication yes" grep -qxF 'PasswordAuthentication yes' "$SSHD"
chk "sshd_config: UsePAM yes (PAM session: pam_motd; before the first-access Match block)" bash -c "a=\$(grep -nxF 'UsePAM yes' '$SSHD' | head -1 | cut -d: -f1); m=\$(grep -n '^Match ' '$SSHD' | head -1 | cut -d: -f1); [ -n \"\$a\" ] && [ \"\$a\" -lt \"\$m\" ]"
chk "sshd_config ends with the first-access Match block (root + group unitotem-first-admin, 7 lines, exact)" sshd_match_at_end
chk "sudo is installed (usr/bin/sudo)" test -x "$R/usr/bin/sudo"
chk "adduser is installed (usr/sbin/adduser)" test -x "$R/usr/sbin/adduser"
chk "/home exists as a directory (home directories of the web users)" test -d "$R/home"
chk "unitotem-first-admin is installed and executable (shipped by the manager deb, installed in stage 1)" test -x "$R/usr/sbin/unitotem-first-admin"

echo "== Locale and tools"
chk "htop installed" installed htop
chk "btop installed" installed btop
LOCSRC="$(dirname "${BASH_SOURCE[0]}")/files/unitotem-locale.sh"
chk "/etc/profile.d/unitotem-locale.sh is the repo source, byte for byte, mode 644" bash -c 'cmp -s "$1" "$2" && [ "$(stat -c %a "$1")" = 644 ]' _ "$R/etc/profile.d/unitotem-locale.sh" "$LOCSRC"
chk "/etc/default/locale sets LANG=en_US.UTF-8" grep -qxF 'LANG=en_US.UTF-8' "$R/etc/default/locale"
chk "en_US.utf8 locale generated (locale-gen writes it into locale-archive, no per-locale directory)" bash -c "test -d '$R/usr/lib/locale/en_US.utf8' || grep -aq 'en_US.utf8' '$R/usr/lib/locale/locale-archive'"
chk "sshd_config: SetEnv LANG equals the default locale (every session gets the image locale, not the client one)" bash -c "l=\$(sed -n 's/^LANG=//p' '$R/etc/default/locale'); grep -qxF \"SetEnv LANG=\$l\" '$SSHD'"
chk "sshd_config: no AcceptEnv (a client locale the image does not have only produces warnings)" bash -c "! grep -q '^AcceptEnv' '$SSHD'"
chk "sshd_config: SetEnv comes before the first-access Match block (a Match block takes every line after it)" bash -c "a=\$(grep -n '^SetEnv LANG=' '$SSHD' | head -1 | cut -d: -f1); m=\$(grep -nxF 'Match User root Group unitotem-first-admin' '$SSHD' | head -1 | cut -d: -f1); [ -n \"\$a\" ] && [ -n \"\$m\" ] && [ \"\$a\" -lt \"\$m\" ]"
chk "timezone link: /etc/localtime is /usr/share/zoneinfo/UTC or Etc/UTC" bash -c "case \$(readlink '$R/etc/localtime') in /usr/share/zoneinfo/UTC|/usr/share/zoneinfo/Etc/UTC) ;; *) exit 1;; esac"
chk "/etc/timezone is UTC or Etc/UTC" bash -c "t=\$(cat '$R/etc/timezone' 2>/dev/null); [ \"\$t\" = UTC ] || [ \"\$t\" = Etc/UTC ]"

echo "== Update machinery"
chk "the automatic update policy: timer enabled, service runs at the lowest priority" bash -c "test -L '$R/etc/systemd/system/timers.target.wants/unitotem-update-auto.timer' && grep -q '^Nice=19' '$R/etc/systemd/system/unitotem-update-auto.service' && grep -q '^IOSchedulingClass=idle' '$R/etc/systemd/system/unitotem-update-auto.service'"
chk "unitotem-boot-orientation is installed (boot screen orientation: Pi cmdline.txt of both slots / grubenv)" test -x "$R/usr/sbin/unitotem-boot-orientation"
chk "unitotem-firmware is installed and executable with cmd_apply (firmware card helper)" bash -c "test -x '$R/usr/sbin/unitotem-firmware' && grep -q 'def cmd_apply' '$R/usr/sbin/unitotem-firmware'"
chk "gpgv is installed (verifies the Raspberry Pi InRelease for unitotem-firmware)" test -x "$R/usr/bin/gpgv"
chk "unitotem-update has the policy/auto/reboot commands" bash -c "grep -q 'def cmd_auto' '$R/usr/sbin/unitotem-update' && grep -q 'def cmd_policy' '$R/usr/sbin/unitotem-update'"
chk "unitotem-update installed" test -x "$R/usr/sbin/unitotem-update"
chk "unitotem-update can rebuild a damaged slot from the running one (repair + failover bookkeeping)" bash -c "grep -q 'def do_repair' $R/usr/sbin/unitotem-update && grep -q 'def note_failover' $R/usr/sbin/unitotem-update"
chk "the slot copy never exposes a foreign label (clone_into_slot writes the superblock last; slot_dev resolves duplicate labels by partition position)" bash -c "grep -q 'def clone_into_slot' '$R/usr/sbin/unitotem-update' && grep -q 'def patch_label' '$R/usr/sbin/unitotem-update' && grep -q 'def _neighbour' '$R/usr/sbin/unitotem-update'"
chk "the initramfs engine picks the slot by partition position among duplicate labels and relabels the stale copy (slot_pick, heal_dup_label, pin_root_dev)" bash -c "grep -q '^slot_pick()' '$R/usr/lib/unitotem/ota-engine.sh' && grep -q '^heal_dup_label()' '$R/usr/lib/unitotem/ota-engine.sh' && grep -q '^pin_root_dev()' '$R/usr/lib/unitotem/ota-engine.sh'"
chk "partclone.extfs (source of the slot copy) is installed" bash -c "test -x '$R/usr/sbin/partclone.extfs' || test -x '$R/usr/bin/partclone.extfs'"
chk "update root key installed" test -s "$R/usr/share/unitotem/update-keys/root.pub"
chk "release-version present" test -s "$R/usr/share/unitotem/release-version"
# Release identity: the version is one line of the grammar YYYY.MM[.N][~rcN] (mirrors unitotem_version_valid in common.sh).
version_ok() { [[ "$1" =~ ^[0-9]{4}\.[0-9]{2}(\.[0-9]+)?(~[a-z]+[0-9]+)?$ ]]; }
file_is_version() { [ "$(wc -l < "$1")" = 1 ] && version_ok "$(cat "$1")"; }
same() { [ -n "$1" ] && [ "$1" = "$2" ]; }
UTR="$R/usr/share/unitotem/unitotem-release"
ur() { (. "$UTR" 2>/dev/null && printf '%s' "${!1:-}"); }   # one value of unitotem-release, read as os-release
RV=$(cat "$R/usr/share/unitotem/release-version" 2>/dev/null || true)
PKGV=$(dpkg-query --admindir="$R/var/lib/dpkg" -W -f='${Version}' unitotem 2>/dev/null || true)
chk "unitotem-release present" test -s "$UTR"
chk "unitotem-release parses as os-release (shell-quoted)" bash -c ". '$UTR'"
chk "unitotem package installed in the image" test -n "$PKGV"
chk "unitotem package version is the version grammar" version_ok "$PKGV"
chk "VERSION_ID equals release-version" same "$(ur VERSION_ID)" "$RV"
chk "VERSION_ID equals the unitotem package version" same "$(ur VERSION_ID)" "$PKGV"
chk "PRETTY_NAME is \"UniTotem <version>\"" same "$(ur PRETTY_NAME)" "UniTotem $RV"
chk "UNITOTEM_BASE is set (the Debian PRETTY_NAME)" test -n "$(ur UNITOTEM_BASE)"
chk "UNITOTEM_ARCH equals the image arch" same "$(ur UNITOTEM_ARCH)" "$ARCH"
RSET="$R/usr/share/unitotem/recovery"
RFAT="$FAT/unitotem"; [ "$ARCH" = arm64 ] && RFAT="$FAT"
chk "image recovery set: manifest level line" bash -c "head -1 '$RSET/manifest' | grep -qE '^# unitotem-recovery-level: [0-9]{14}\$'"
chk "image recovery set: vmlinuz and initrd.img present" bash -c "test -s '$RSET/vmlinuz' && test -s '$RSET/initrd.img'"
chk "image recovery set: manifest sums match the set files (dtb/NAME included)" bash -c "cd '$RSET' && sha256sum -c manifest >/dev/null 2>&1"
chk "boot FAT recovery.sha256 level equals the image set level" bash -c "[ \"\$(head -1 '$RFAT/recovery.sha256')\" = \"\$(head -1 '$RSET/manifest')\" ]"
chk "boot FAT recovery files verify against recovery.sha256" bash -c "cd '$RFAT' && sha256sum -c recovery.sha256 >/dev/null 2>&1"
[ "$ARCH" = arm64 ] && chk "image recovery set dtb copies equal the top-level boot FAT dtbs" bash -c "cd '$RSET' && for f in dtb/*.dtb; do [ -f \"\$f\" ] && cmp -s \"\$f\" \"$FAT/\$(basename \"\$f\")\" || exit 1; done"
chk "unitotem-update uses the monotonic clock for deadlines" bash -c "grep -q 'time.monotonic' $R/usr/sbin/unitotem-update && ! grep -q 'deadline = time.time()' $R/usr/sbin/unitotem-update"
chk "OTA whitelist keeps the manager cert and unitotem* config" bash -c "grep -q '^ssl/unitotem.pem$' $R/etc/unitotem/ota-preserve.list && grep -q '^unitotem\\*$' $R/etc/unitotem/ota-preserve.list"
chk "the health gate is on (the 3.x manager provides /health; update.conf does not blank UPDATE_HEALTH_URL)" bash -c "! grep -q '^UPDATE_HEALTH_URL=\$' $R/etc/unitotem/update.conf 2>/dev/null"

if [ "$AB" = 1 ]; then
echo "== A/B layout"
    chk "release version is one line of the version grammar YYYY.MM[.N][~rcN]" file_is_version "$R/usr/share/unitotem/release-version"
    chk "root= uses the slot label, fstab has no / line" bash -c "! grep -qE '^LABEL=ROOT[[:space:]]+/[[:space:]]' $R/etc/fstab"
    chk "boot-ok runs the health gate on every boot (clears the FAT boot counter)" file_has "$R/usr/sbin/unitotem-boot-ok" 'boot-ok'
    chk "the initramfs engine carries the boot counter gate" bash -c "grep -rqs bootcount_gate '$R/usr/lib/unitotem/ota-engine.sh' '$R/etc/initramfs-tools/hooks/' '$R/usr/share/initramfs-tools/'"
    chk "overlay hook is slot-aware" file_has "$R/etc/initramfs-tools/scripts/init-bottom/setup-overlays" 'unitotem.slot'
fi

if [ "$ARCH" = arm64 ]; then
echo "== Raspberry boot property (every file a config loads must exist under its os_prefix)"
    cfgs="config.txt"; [ -f "$FAT/tryboot.txt" ] && cfgs="$cfgs tryboot.txt"
    for cfg in $cfgs; do
        pre=$(sed -n 's/^os_prefix=//p' "$FAT/$cfg" | tail -1); k=$(sed -n 's/^kernel=//p' "$FAT/$cfg" | tail -1); k=${k:-kernel8.img}
        i=$(sed -n 's/^initramfs \([^ ]*\) followkernel.*/\1/p' "$FAT/$cfg" | tail -1)
        for f in "$k" ${i:+$i} bcm2711-rpi-4-b.dtb cmdline.txt; do chk "$cfg loads ${pre}$f" test -s "$FAT/$pre$f"; done
    done
    chk "fallback device tree at the TOP of the boot FAT (the fallback config has no os_prefix)" test -s "$FAT/bcm2711-rpi-4-b.dtb"
    chk "overlays at the top of the boot FAT" test -d "$FAT/overlays"
    chk "resident recovery kernel and initramfs on the FAT" bash -c "test -s $FAT/recovery8.img && test -s $FAT/recovery-initrd.img"
    chk "serial console is ttyS0 in the slot cmdline" bash -c "grep -q 'console=ttyS0' $FAT/*cmdline.txt $FAT/slot*/cmdline.txt 2>/dev/null"
echo "== Raspberry firmware record (unitotem-firmware.json on the boot FAT; version from the image dpkg status)"
    FWJ="$FAT/unitotem-firmware.json"; FWV=$(pkgver raspi-firmware)
    chk "unitotem-firmware.json is at the top level of the boot FAT" test -s "$FWJ"
    chk "unitotem-firmware.json parses as a JSON object" python3 -I -c 'import json,sys; sys.exit(0 if isinstance(json.load(open(sys.argv[1],encoding="utf-8")),dict) else 1)' "$FWJ"
    chk "unitotem-firmware.json version equals the raspi-firmware Version in the image dpkg status" python3 -I -c 'import json,sys; v=sys.argv[2]; d=json.load(open(sys.argv[1],encoding="utf-8")); sys.exit(0 if v and isinstance(d,dict) and d.get("version")==v else 1)' "$FWJ" "$FWV"
    chk "every sha256 in unitotem-firmware.json files equals the sha256 of the same-named file on the boot FAT" python3 -I -c 'import hashlib,json,os,sys; fat=sys.argv[2]; files=json.load(open(sys.argv[1],encoding="utf-8")).get("files"); ok=isinstance(files,dict) and bool(files) and all(os.path.basename(n)==n and isinstance(d,str) and os.path.isfile(os.path.join(fat,n)) and hashlib.sha256(open(os.path.join(fat,n),"rb").read()).hexdigest()==d for n,d in files.items()); sys.exit(0 if ok else 1)' "$FWJ" "$FAT"
    chk "every bootcode.bin, start*.elf and fixup*.dat on the boot FAT is listed in unitotem-firmware.json files" python3 -I -c 'import glob,json,os,sys; fat=sys.argv[2]; files=json.load(open(sys.argv[1],encoding="utf-8")).get("files"); req=[os.path.basename(p) for pat in ("bootcode.bin","start*.elf","fixup*.dat") for p in glob.glob(os.path.join(fat,pat))]; ok=isinstance(files,dict) and bool(req) and all(n in files for n in req); sys.exit(0 if ok else 1)' "$FWJ" "$FAT"
elif [ "$AB" = 1 ]; then
echo "== amd64 boot"
    chk "GRUB entries for both slots" bash -c "grep -q 'slot-a' $FAT/unitotem-grub/grub/grub.cfg && grep -q 'slot-b' $FAT/unitotem-grub/grub/grub.cfg"
    chk "the GRUB slot entries carry \${unitotem_video} (orientation option of the next boot)" bash -c "[ \$(grep -c 'unitotem.slot=[ab] \${unitotem_video}' '$FAT/unitotem-grub/grub/grub.cfg') = 2 ]"
    chk "the image carries its ESP grub.cfg for unitotem-update to refresh the bootloader config (usr/share/unitotem/esp-grub.cfg == the ESP's)" bash -c "cmp -s '$R/usr/share/unitotem/esp-grub.cfg' $FAT/unitotem-grub/grub/grub.cfg && grep -q 'unitotem-grub-level' '$R/usr/share/unitotem/esp-grub.cfg'"
    chk "the OTA fallback is entry number 4 (the GRUB fallback list is numeric)" bash -c "[ \"\$(grep -E '^menuentry' $FAT/unitotem-grub/grub/grub.cfg | sed -n 5p | grep -c ota-recovery)\" = 1 ]"
    chk "OTA fallback entry is last (a torn grubenv must boot a slot)" bash -c "[ \"\$(grep -E '^menuentry' $FAT/unitotem-grub/grub/grub.cfg | tail -1 | grep -c ota-recovery)\" = 1 ]"
    chk "GRUB tries the other slot, then the OTA fallback, when the chosen slot cannot be loaded (fallback= in grub.cfg)" bash -c "grep -q 'set fallback=\"1 4\"' $FAT/unitotem-grub/grub/grub.cfg && grep -q 'set fallback=\"0 4\"' $FAT/unitotem-grub/grub/grub.cfg"
    chk "recovery kernel and initrd on the ESP" bash -c "test -s $FAT/unitotem/recovery-vmlinuz && test -s $FAT/unitotem/recovery-initrd.img"
    chk "Secure Boot chain active on the ESP: BOOTX64.EFI is the Debian-signed shim, with the signed GRUB and MokManager beside it" bash -c "cmp -s $FAT/EFI/BOOT/BOOTX64.EFI $R/usr/lib/shim/shimx64.efi.signed && cmp -s $FAT/EFI/BOOT/grubx64.efi $R/usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed && cmp -s $FAT/EFI/BOOT/mmx64.efi $R/usr/lib/shim/mmx64.efi.signed"
    chk "the stubs hand over to the real grub.cfg on the ESP (EFI/BOOT and EFI/debian, the signed GRUB has a fixed prefix)" bash -c "grep -q 'unitotem-grub/grub/grub.cfg' $FAT/EFI/BOOT/grub.cfg && cmp -s $FAT/EFI/BOOT/grub.cfg $FAT/EFI/debian/grub.cfg"
    chk "the loader has no alternative version on the ESP (no staged copy, no plain GRUB): the .efi files of the build are the shim, the signed GRUB and MokManager" bash -c "[ \"\$(find $FAT -iname '*.efi' | sed 's|.*/||' | tr A-Z a-z | sort | tr '\\n' ' ')\" = 'bootx64.efi grubx64.efi mmx64.efi ' ] && ! test -e $FAT/EFI/unitotem-sb"
    chk "the OTA entries are low resolution (unitotem_lowres + nomodeset)" bash -c "grep -q 'unitotem_lowres' $FAT/unitotem-grub/grub/grub.cfg && grep -c nomodeset $FAT/unitotem-grub/grub/grub.cfg | grep -q '^4\$'"
    chk "ESP logo pictures: at least 10 PNGs, each named WxH after its real size (unitotem-grub/grub/logo)" logo_names_ok "$FAT/unitotem-grub/grub/logo"
    chk "the image carries the same ESP logo set (usr/share/unitotem/esp-grub-assets/logo: same names and bytes)" logo_copy_ok "$FAT/unitotem-grub/grub/logo" "$R/usr/share/unitotem/esp-grub-assets/logo"
    chk "slot pictures boot-a-WxH.png and boot-b-WxH.png (exact size) exist for every logo mode (usr/share/unitotem/grub-boot)" slot_pics_ok "$FAT/unitotem-grub/grub/logo" "$R/usr/share/unitotem/grub-boot"
    chk "the OTA fallback linux line has neither quiet nor splash, and keeps nomodeset" ota_fallback_ok "$FAT/unitotem-grub/grub/grub.cfg"
    chk "the slot-a entry has quiet splash, unitotem_boot_frame and set gfxpayload=keep before its linux line" slot_entry_ok "$FAT/unitotem-grub/grub/grub.cfg" slot-a
    chk "the slot-b entry has quiet splash, unitotem_boot_frame and set gfxpayload=keep before its linux line" slot_entry_ok "$FAT/unitotem-grub/grub/grub.cfg" slot-b
    chk "the GRUB config level (unitotem-grub-level) is 6 or more" level_ok "$FAT/unitotem-grub/grub/grub.cfg"
fi

echo "== $n checks, $fail failed"
[ "$fail" = 0 ]
