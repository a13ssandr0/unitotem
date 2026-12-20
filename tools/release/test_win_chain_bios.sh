#!/bin/bash
# Rehearsal of the Windows-started install on a legacy-BIOS PC, no hardware: the payload kernel/initrd boot in QEMU/SeaBIOS with the
# command line rendered from menu.lst.template and a per-PC key, on a disk laid out like a Windows 10 MBR PC; remote-deploy.sh deploy
# writes the image; the disk then boots alone and the web UI must show the first-access page.
#   tools/release/test_win_chain_bios.sh PAYLOAD_DIR IMAGE.img.xz     (PAYLOAD_DIR = unzipped unitotem-windows-installer/payload)
# Scratch: work/win-chain-bios/. Sentinel: DONE (last line = result).
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PAY=$(cd "${1:?payload dir}" && pwd); IMG=$(readlink -f "${2:?image}")
W="$DIR/work/win-chain-bios"; mkdir -p "$W"
FB=2372; WEB=8473; DISK="$W/laptop.img"; ok=0; fail=0
rm -f "$W/DONE" "$W"/*.log
check() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok=$((ok + 1)); echo "PASS: $n"; else fail=$((fail + 1)); echo "FAIL: $n"; fi; }
cleanup() { systemctl --user stop qemu-win-fb qemu-win-disk 2>/dev/null; rm -f "$DISK" "$W/sysres.ntfs" "$W/cdrive.ntfs"; }
finish() { echo "$ok passed, $fail failed" | tee "$W/DONE"; }
trap 'cleanup; [ -s "$W/DONE" ] || finish' EXIT

# per-PC key pair as win-install-server.py makes it
rm -f "$W/id_ed25519" "$W/id_ed25519.pub"; ssh-keygen -q -t ed25519 -N '' -C unitotem-deploy -f "$W/id_ed25519"
TOKEN=$(awk '{printf "%s %s", $1, $2}' "$W/id_ed25519.pub" | base64 -w0)
# command line exactly as Install-UniTotem.ps1 renders menu.lst.template
APPEND=$(grep '^kernel ' "$PAY/menu.lst.template" | sed -e 's/^kernel [^ ]* //' -e "s/@AUTHKEY@/ unitotem.ota.authkey=$TOKEN/")
echo "append: ${APPEND%%authkey=*}authkey=<token>"

# Windows 10 legacy-BIOS disk: MBR, p1 System Reserved (NTFS 0x07, active), p2 C: (NTFS 0x07)
rm -f "$DISK"; truncate -s 60G "$DISK"
printf 'label: dos\nunit: sectors\n\nstart=2048, size=1024000, type=7, bootable\nstart=1026048, type=7\n' | sfdisk -q "$DISK"
SZ2=$(( $(stat -c %s "$DISK") / 512 - 1026048 ))
truncate -s $((1024000 * 512)) "$W/sysres.ntfs"; truncate -s $((SZ2 * 512)) "$W/cdrive.ntfs"
mkntfs -F -Q -q -L System-Reserved "$W/sysres.ntfs" >/dev/null; mkntfs -F -Q -q -L Windows "$W/cdrive.ntfs" >/dev/null
dd if="$W/sysres.ntfs" of="$DISK" bs=512 seek=2048 conv=notrunc status=none; dd if="$W/cdrive.ntfs" of="$DISK" bs=512 seek=1026048 conv=notrunc status=none
rm -f "$W/sysres.ntfs" "$W/cdrive.ntfs"
sfdisk -l "$DISK" | tail -4

qemu_args() {   # MODE
    echo -enable-kvm -cpu host -smp 4 -m 4096 -machine q35 -display none -no-reboot -drive "file=$DISK,if=virtio,format=raw" \
        -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$FB-:2222,hostfwd=tcp:127.0.0.1:$WEB-:443" -device virtio-net-pci,netdev=n0 -serial "file:$W/qemu-$1.log"
}
systemd-run --user --unit=qemu-win-fb --collect timeout 1800 qemu-system-x86_64 $(qemu_args fb) -kernel "$PAY/vmlinuz" -initrd "$PAY/initrd.img" \
    -append "$APPEND" >/dev/null 2>&1
up=0; for _ in $(seq 1 60); do
    timeout 4 bash -c "exec 3<>/dev/tcp/127.0.0.1/$FB && head -c 20 <&3" 2>/dev/null | grep -q dropbear && { up=1; break; }; sleep 4; done
check "the OTA environment of the payload answers on 2222" [ "$up" = 1 ]
[ "$up" = 1 ] || exit 1
docker run --rm --privileged --network host --shm-size=24g -v "$DIR:/repo" -v "$(dirname "$IMG"):/img:ro" -v /dev:/dev \
    -e UNITOTEM_BACKUP_DIR=/repo/work/win-chain-bios/backups -e OTA_FALLBACK_KEY=/repo/work/win-chain-bios/id_ed25519 unitotem-deploy-e2e \
    bash /repo/deploy/script/remote-deploy.sh deploy 127.0.0.1:$FB --port 9710 --image "/img/$(basename "$IMG")" --yes > "$W/deploy.log" 2>&1; rc=$?
check "deploy exits 0" [ "$rc" = 0 ]
check "login is the per-PC key" grep -q 'Logged in to the fallback as root (key)' "$W/deploy.log"
check "the log reaches the reboot into the restored system" grep -q 'Recovery sequence sent' "$W/deploy.log"
systemctl --user stop qemu-win-fb 2>/dev/null
systemd-run --user --unit=qemu-win-disk --collect timeout 900 qemu-system-x86_64 $(qemu_args disk) >/dev/null 2>&1
code=000; for _ in $(seq 1 90); do code=$(curl -sk -m 5 -o /dev/null -w '%{http_code} %{redirect_url}' "https://127.0.0.1:$WEB/login"); case "$code" in 000*) sleep 8 ;; *) break ;; esac; done
check "the deployed system boots (BIOS) and the web UI shows the first-access page" bash -c "echo '$code' | grep -q '307 .*/setup'"
finish; [ "$fail" = 0 ]
