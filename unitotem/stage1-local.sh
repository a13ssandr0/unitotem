#!/bin/bash
# Stage 1, local layer: the locally built packages (build/extra-debs/<arch>/), the OTA payload, the removals the shipped system does not need,
# and the package-lock check, applied to the base of stage1-packages.sh (stage1-base.tar.gz) -> stage1.tar.gz.
# Runs the same code in a full build (the base script continues here in the same tree) and alone when only a local package, the OTA payload
# or this script changed; the base then comes from its tarball and nothing from the archives is installed again unless a local package
# needs a dependency the base lacks (apt then resolves it under the lock pins and the snapshot sources the base left in place).
set -euo pipefail
source /unitotem/common.sh
source /unitotem/stage1-lib.sh

echo "=== Stage 1L: local packages, removals, lock check (ARCH=${ARCH}) ==="
check_local_debs

# What the base recorded: whether it ran under a lock, and the time the snapshot was read (the date of a lock frozen by this build).
[ -f "${WORK_DIR}/stage1-base.meta" ] || { echo "ERROR: ${WORK_DIR}/stage1-base.meta is missing: run stage 1 (base) first" >&2; exit 1; }
PKGLOCKED=0; PKGLOCK_FROZEN_AT=""; PKGLOCK_SHA=none
source "${WORK_DIR}/stage1-base.meta"
PKGLOCK_FILE="/unitotem/locks/${ARCH}.lock"
CUR_SHA=none; [ ! -f "$PKGLOCK_FILE" ] || CUR_SHA=$(sha256sum "$PKGLOCK_FILE" | cut -d' ' -f1)
[ "$CUR_SHA" = "$PKGLOCK_SHA" ] || { echo "ERROR: the package lock changed since the base was built: rebuild stage 1 (FORCE_STAGE=1)" >&2; exit 1; }

if [ "${STAGE1_TREE_READY:-0}" != 1 ]; then
    rm -rf "${ROOTFS}"
    mkdir -p "${ROOTFS}"
    echo "Extracting stage 1 base..."
    tar -I pigz -C "${ROOTFS}" -xf "${WORK_DIR}/stage1-base.tar.gz"
fi

if [ "$NATIVE_BUILD" = 1 ]; then
    nb_setup
else
    ensure_qemu
    mount_chroot
    install_policy_rc
fi
# Same build-time settings as the base (see stage1-packages.sh): download cache, no fsync per file.
if [ -d /aptcache ]; then
    mkdir -p "/aptcache/${ARCH}/partial" "${ROOTFS}/var/cache/apt/archives"
    mountpoint -q "${ROOTFS}/var/cache/apt/archives" || mount --bind "/aptcache/${ARCH}" "${ROOTFS}/var/cache/apt/archives"
fi
mkdir -p "${ROOTFS}/etc/apt/apt.conf.d"
echo 'Dpkg::Options { "--force-unsafe-io"; };' > "${ROOTFS}/etc/apt/apt.conf.d/99-build-unsafe-io"

# ---------- OTA payload (deploy/script/ota-engine.sh, unitotem/files/ota-hook) ----------
# One package list covers both the resident fallback (unitotem/stage1-recovery-initrd.sh builds it from this rootfs) and the real system's
# initramfs (stage2). The files are installed here, not in the base, so that a change of the engine, the hook or the list does not redo the base.
mkdir -p "${ROOTFS}/usr/lib/unitotem"
install -m 755 /unitotem/files/ota-engine.sh "${ROOTFS}/usr/lib/unitotem/ota-engine.sh"
ln -sf /usr/lib/unitotem/ota-engine.sh "${ROOTFS}/usr/sbin/unitotem-ota-engine"
install -m 755 /unitotem/files/ota-hook "${ROOTFS}/etc/initramfs-tools/hooks/unitotem-ota"
# the names the hook copies (read by the hook and by unitotem/ninitrd/lists.py); image-owned, so under /usr/share
mkdir -p "${ROOTFS}/usr/share/unitotem-ota"
install -m 644 /unitotem/files/ota-initrd.list "${ROOTFS}/usr/share/unitotem-ota/ota-initrd.list"
# zstd -19 instead of the gzip that mkinitramfs falls back to when zstd is missing in the chroot: ~25% smaller, the Pi kernel has CONFIG_RD_ZSTD.
mkdir -p "${ROOTFS}/etc/initramfs-tools/conf.d"
printf 'COMPRESS=zstd\nCOMPRESSLEVEL=19\n' > "${ROOTFS}/etc/initramfs-tools/conf.d/unitotem-compress"
mkdir -p "${ROOTFS}/etc/unitotem"

# ---------- UniTotem packages ----------

# Every .deb in build/extra-debs/<arch>/ is installed over what the apt repository provided,
# so an image can carry a manager build that is not published.
if ls "$LOCAL_DEB_DIR"/*.deb >/dev/null 2>&1; then
    mkdir -p "${ROOTFS}/tmp/extra-debs"
    printf 'local .deb installed: %s\n' "$LOCAL_DEB_DIR"/*.deb
    cp "$LOCAL_DEB_DIR"/*.deb "${ROOTFS}/tmp/extra-debs/"
    if [ "$NATIVE_BUILD" = 1 ]; then
        rootfs_apt install -y --no-install-recommends --allow-downgrades "${ROOTFS}"/tmp/extra-debs/*.deb
    else
        chroot "${ROOTFS}" sh -c "DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --allow-downgrades /tmp/extra-debs/*.deb"
    fi
    # haproxy (a dependency of the repository's 2.x manager) would answer ports 80/443
    # with a 503; the 3.x manager binds them itself.
    if rootfs_dpkg -s haproxy >/dev/null 2>&1; then
        rootfs_apt purge -y haproxy
    fi
    rm -rf "${ROOTFS}/tmp/extra-debs"
fi


# ---------- Clean up ----------
rm -f "${ROOTFS}/etc/apt/apt.conf.d/99-build-unsafe-io" "${ROOTFS}/etc/apt/preferences.d/98-unitotem-stage1-skip"
# Unmount the cache BEFORE apt-get clean: clean empties the archive directory, which would wipe the cache.
mountpoint -q "${ROOTFS}/var/cache/apt/archives" && umount "${ROOTFS}/var/cache/apt/archives"

# ---------- Remove what the shipped system does not need ----------
# Chromium and the compilers are removed: updates are whole images, nothing is built or
# upgraded in place at runtime. Chromium (arm64 only) came in as a recommended dependency
# of the 2.x manager; the compilers come in through build-essential (python3-pip on arm64,
# dkms on amd64). The removal list is printed first and the NVIDIA module is asserted after.
purge_list() { # names from $@ that are actually installed
    local p; for p in "$@"; do rootfs_dpkg_query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'ok installed' && echo "$p"; done
    # Always succeed: the loop's status is that of the last name, which would stop the build under set -e.
    return 0
}
# Libraries the product never loads, pulled in by Recommends or by a Depends that links nothing:
#  - mesa-vulkan-drivers: the viewer renders through ANGLE-GL (libgallium keeps llvmpipe and radeonsi); nothing depends on it.
# No NVIDIA library is listed: the NVIDIA set is installed with --no-install-recommends and pulls no CUDA, NVDEC or Vulkan ICD library
# (simulated against NVIDIA's repository, 2026-11-08). libnvidia-allocator1, libnvidia-egl-gbm1 and libgles-nvidia* are needed by labwc.
# apt (not dpkg --force-depends): the dry run shows what else would go, and the DKMS module is asserted afterwards.
# Before the compilers are force-purged below: afterwards dpkg has unmet dependencies (linux-headers needs gcc-14) and apt refuses to remove anything.
REMOVE_LIBS=$(purge_list mesa-vulkan-drivers)
echo ">>> removing unused libraries (apt): $(echo $REMOVE_LIBS)"
if [ -n "$(echo $REMOVE_LIBS)" ]; then
    # shellcheck disable=SC2086
    { rootfs_apt -s purge $REMOVE_LIBS 2>&1 | grep -E '^(Remv|E:)' | sed 's/^/    dry-run: /'; } || true
    # shellcheck disable=SC2086
    rootfs_apt purge -y $REMOVE_LIBS
fi
if [ "$ARCH" = "arm64" ]; then
    REMOVE=$(purge_list chromium chromium-browser chromium-common chromium-l10n rpi-chromium-mods)
    echo ">>> removing (arm64, apt): $(echo $REMOVE)"
    if [ -n "$REMOVE" ]; then
        # shellcheck disable=SC2086
        { rootfs_apt -s purge $REMOVE 2>&1 | grep -E '^(Remv|E:)' | sed 's/^/    dry-run: /'; } || true   # informational only: must never stop the build
        # shellcheck disable=SC2086
        rootfs_apt purge -y $REMOVE
    fi
    # The compilers go with dpkg --force-depends, not apt: `apt-get purge cpp` would also take
    # packages that depend on cpp. Harmless unmet-dependency note in `dpkg --audit`.
    REMOVE_CC=$(purge_list build-essential gcc g++ cpp gcc-14 g++-14 cpp-14 \
                           gcc-aarch64-linux-gnu g++-aarch64-linux-gnu cpp-aarch64-linux-gnu \
                           gcc-14-aarch64-linux-gnu g++-14-aarch64-linux-gnu cpp-14-aarch64-linux-gnu)
    echo ">>> removing (arm64, dpkg --force-depends): $(echo $REMOVE_CC)"
    # shellcheck disable=SC2086
    [ -z "$REMOVE_CC" ] || rootfs_dpkg --force-depends --purge $REMOVE_CC
    # the manager must still be there: apt may have taken it along if it had a hard dependency on any of the above
    rootfs_dpkg_query -W -f='${Status}' unitotem-manager | grep -q 'ok installed' \
        || { echo "ERROR: removing Chromium/compilers also removed unitotem-manager" >&2; exit 1; }
else
    # The image is updated as a whole and nothing builds at runtime: DKMS, the NVIDIA module sources, the kernel headers and the compilers
    # have no function on a device. The built modules move into the package unitotem-nvidia-modules first (the prerm of
    # nvidia-kernel-open-dkms runs `dkms remove`, which deletes them), then everything is purged with apt, so `apt-get check` stays clean and
    # `apt-get install` works as on Debian (dpkg --force-depends purges left linux-headers and nvidia-kernel-open-dkms with unmet dependencies).
    KVER=$(rootfs_kver)
    NVVER=$(rootfs_dpkg_query -W -f='${Version}' nvidia-kernel-open-dkms)
    package_nvidia_modules "$KVER" "$NVVER" "${ROOTFS}/tmp/unitotem-nvidia-modules.deb"
    [ ! -e "${ROOTFS}/var/lib/dkms/mok.pub" ] || cp -p "${ROOTFS}/var/lib/dkms/mok.pub" "${ROOTFS}/tmp/mok.pub"
    # dpkg-query exits 1 for a pattern that matches nothing: the status of the pipeline is not used
    BUILD_TOOLS=$( { rootfs_dpkg_query -W -f='${Package} ${Status}\n' 'linux-headers-*' 'linux-kbuild-*' 'linux-compiler-*' 2>/dev/null || true; } | awk '$NF=="installed" {print $1}')
    REMOVE=$(purge_list dkms nvidia-kernel-open-dkms build-essential gcc g++ cpp gcc-14 g++-14 cpp-14 gcc-14-for-host cpp-14-for-host \
                        gcc-x86-64-linux-gnu g++-x86-64-linux-gnu cpp-x86-64-linux-gnu \
                        gcc-14-x86-64-linux-gnu g++-14-x86-64-linux-gnu cpp-14-x86-64-linux-gnu)
    REMOVE="$(echo $BUILD_TOOLS $REMOVE)"
    echo ">>> removing (amd64, apt purge --auto-remove): $REMOVE"
    # shellcheck disable=SC2086
    { rootfs_apt -s purge --auto-remove $REMOVE 2>&1 | grep -E '^(Purg|E:)' | sed 's/^/    dry-run: /'; } || true
    # shellcheck disable=SC2086
    rootfs_apt purge -y --auto-remove $REMOVE
    rootfs_apt install -y --no-install-recommends /tmp/unitotem-nvidia-modules.deb
    [ ! -e "${ROOTFS}/tmp/mok.pub" ] || { mkdir -p "${ROOTFS}/var/lib/dkms"; cp -p "${ROOTFS}/tmp/mok.pub" "${ROOTFS}/var/lib/dkms/mok.pub"; }
    rm -f "${ROOTFS}/tmp/mok.pub" "${ROOTFS}/tmp/unitotem-nvidia-modules.deb"
    nvidia_module_present "$KVER" \
        || { echo "ERROR: the NVIDIA module disappeared when removing the build tools" >&2; exit 1; }
    rootfs_dpkg_query -W -f='${Status}' unitotem-manager | grep -q 'ok installed' \
        || { echo "ERROR: removing the build tools also removed unitotem-manager" >&2; exit 1; }
fi
if [ "$ARCH" = "amd64" ]; then
    KVER=$(rootfs_kver)
    nvidia_module_present "$KVER" \
        || { echo "ERROR: the NVIDIA module disappeared when removing the NVIDIA extras" >&2; exit 1; }
fi
# The NVIDIA module (amd64) is signed with a DKMS key generated in this build
# (/var/lib/dkms/mok.key). That private key would be the same on every device, and a device
# that enrolled mok.pub (Secure Boot) would accept modules signed by anyone holding the image.
# Nothing at runtime needs it: keep only the public certificate.
if [ "$ARCH" = "amd64" ] && [ -e "${ROOTFS}/var/lib/dkms/mok.key" ]; then
    rm -f "${ROOTFS}/var/lib/dkms/mok.key"
    echo ">>> removed the DKMS module-signing private key from the image (mok.pub kept)"
fi
# No X server on the image: the NVIDIA driver and a few packages pull xserver-xorg-core in,
# but nothing starts it. Removed with dpkg --force-depends like the compilers; xwayland stays.
XPURGE=$(purge_list xserver-xorg-core xserver-xorg-legacy xserver-xorg xserver-xorg-input-all xserver-xorg-video-all xinit x11-xserver-utils)
echo ">>> removing the X server (dpkg --force-depends): $(echo $XPURGE)"
# shellcheck disable=SC2086
[ -z "$XPURGE" ] || rootfs_dpkg --force-depends --purge $XPURGE
# What the Wayland session needs must have survived the removals above, on every architecture.
for t in labwc wlr-randr wlopm wayvnc; do
    [ -x "${ROOTFS}/usr/bin/$t" ] || [ -x "${ROOTFS}/usr/sbin/$t" ] || [ -x "${ROOTFS}/bin/$t" ] || { echo "ERROR: $t disappeared with the removal of compilers/Chromium" >&2; exit 1; }
done
# ...and so must the libraries behind them (llvmpipe/radeonsi, the ffmpeg chain of wayvnc).
for pkg in mesa-libgallium libllvm19 libneatvnc0 libavcodec61; do
    rootfs_dpkg_query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'ok installed' \
        || { [ "$pkg" = libneatvnc0 ] && rootfs_dpkg_query -W -f='${Status}' libneatvnc1 2>/dev/null | grep -q 'ok installed'; } \
        || { echo "ERROR: $pkg disappeared with the removal of unused libraries" >&2; exit 1; }
done
# Every removal above leaves the dependency tree consistent: `apt-get check` (and so `apt-get install`) works on the device.
rootfs_apt check || { echo "ERROR: apt-get check reports unmet dependencies after the removals (see above)" >&2; exit 1; }
echo ">>> installed size of / after removal: $(du -sxm "${ROOTFS}" | cut -f1) MiB"

if [ "$NATIVE_BUILD" = 1 ]; then
    # trigger-driven caches and guarded postinst blocks, then the traces of the bootstrap tool
    /unitotem/native/nb-finalize
    rm -f "${ROOTFS}/etc/apt/apt.conf.d/99mmdebstrap" "${ROOTFS}/var/lib/dpkg/arch"
fi
rootfs_apt clean
rm -rf "${ROOTFS}/var/lib/apt/lists/"*

if [ "$NATIVE_BUILD" = 1 ]; then
    nb_host_touched
    nb_teardown
else
    remove_policy_rc
    umount_chroot
fi

echo "Saving stage 1 tarball..."
# ---------- Package lock: verify or freeze ----------
if [ "$PKGLOCKED" = 1 ]; then
    python3 /unitotem/pkglock.py verify "$PKGLOCK_FILE" "${ROOTFS}" || { echo "ERROR: the image does not match the package lock (see above): run tools/pkglock.py upgrade ${ARCH} if the packages changed on purpose" >&2; [ -n "${NB_SURVEY:-}" ] || exit 1; }
    # the shipped image does not carry the snapshot sources or the pins (a device never runs apt): back to the ordinary ones
    rm -f "${ROOTFS}/etc/apt/preferences.d/99-unitotem-lock" "${ROOTFS}/etc/apt/apt.conf.d/99-pkglock"
    cat > "${ROOTFS}/etc/apt/sources.list" << EOF
deb http://deb.debian.org/debian ${RELEASE} main contrib non-free non-free-firmware
deb http://deb.debian.org/debian ${RELEASE}-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security ${RELEASE}-security main contrib non-free non-free-firmware
deb http://deb.debian.org/debian ${RELEASE}-backports main contrib non-free non-free-firmware
EOF
elif [ "${PKGLOCK:-on}" != off ]; then
    mkdir -p "${WORK_DIR}"
    python3 /unitotem/pkglock.py freeze "${ROOTFS}" --arch "${ARCH}" --release "${RELEASE}" --snapshot "${PKGLOCK_FROZEN_AT}" --out "${WORK_DIR}/${ARCH}.lock.new"
    echo ">>> NEW package lock in build/${ARCH}/${ARCH}.lock.new: copy it to unitotem/locks/${ARCH}.lock and commit it"
fi
# The NVIDIA repository is a build-time source, like the snapshot sources above: the image carries none of its files (amd64 only, no-op elsewhere).
rm -f "${ROOTFS}/etc/apt/sources.list.d/unitotem-nvidia.list" "${ROOTFS}/usr/share/keyrings/unitotem-nvidia.gpg" "${ROOTFS}/etc/apt/preferences.d/96-unitotem-nvidia"

tar -I pigz -C "${ROOTFS}" -cf "${WORK_DIR}/stage1.tar.gz" .

echo "=== Stage 1 complete ==="
