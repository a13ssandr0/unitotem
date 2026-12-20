#!/bin/bash
# Shared by stage1-packages.sh (base) and stage1-local.sh (local layer). Sourced after common.sh.

# The kernel version of the rootfs. Fails unless /lib/modules holds exactly one kernel: a second one (stable and backports) would make
# the checks below test an arbitrary one.
rootfs_kver() {
    local dirs n
    dirs=$(find "${ROOTFS}/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n') || dirs=""
    n=$(printf '%s' "$dirs" | grep -c . || true)
    if [ "$n" != 1 ]; then
        echo "ERROR: expected exactly one kernel in /lib/modules, found ${n}: $(echo $dirs)" >&2
        return 1
    fi
    echo "$dirs"
}

# The NVIDIA module DKMS builds (nvidia-kernel-open-dkms 620: nvidia.ko, or a compressed nvidia.ko.*) for kernel $1.
nvidia_module_present() {
    ls "${ROOTFS}"/lib/modules/"$1"/updates/dkms/nvidia.ko* >/dev/null 2>&1
}

# package_nvidia_modules KVER NVVER OUT.deb: the modules DKMS built for kernel KVER as the binary package unitotem-nvidia-modules (the
# mechanism of `dkms mkbmdeb`: a binary module package, built with dpkg-deb). Version NVVER+unitotem1 (a local version for the package lock).
# It Provides/Replaces/Conflicts nvidia-kernel-open-dkms at NVVER, so the packages that depend on that name stay satisfied and the two never
# own the same files. The DKMS package, its sources and the kernel headers are purged afterwards (see "Remove what the shipped system does not need").
package_nvidia_modules() {
    local kver="$1" nvver="$2" out="$3" d mods kb
    mods="lib/modules/${kver}/updates/dkms"
    d=$(mktemp -d)
    mkdir -p "$d/DEBIAN" "$d/$mods"
    cp -a "${ROOTFS}/${mods}/." "$d/$mods/"
    kb=$(du -sk "$d/lib" | cut -f1)
    cat > "$d/DEBIAN/control" << CTRL
Package: unitotem-nvidia-modules
Version: ${nvver}+unitotem1
Architecture: amd64
Maintainer: UniTotem <info@unitotem.invalid>
Installed-Size: ${kb}
Section: kernel
Priority: optional
Depends: kmod, firmware-nvidia-gsp (= ${nvver})
Provides: nvidia-kernel-open-dkms (= ${nvver})
Conflicts: nvidia-kernel-open-dkms
Replaces: nvidia-kernel-open-dkms
Description: NVIDIA open kernel modules built for the kernel of this image
 The modules of nvidia-kernel-open-dkms ${nvver} that DKMS built for ${kver} during the image build,
 signed with the key of that build. The image is updated as a whole: nothing rebuilds them on the device.
CTRL
    printf '#!/bin/sh\nset -e\n[ "$1" != configure ] || depmod -a %s || true\n' "$kver" > "$d/DEBIAN/postinst"
    printf '#!/bin/sh\nset -e\n[ "$1" != remove ] || depmod -a %s || true\n' "$kver" > "$d/DEBIAN/postrm"
    chmod 755 "$d/DEBIAN/postinst" "$d/DEBIAN/postrm"
    dpkg-deb --root-owner-group -Zxz -b "$d" "$out" >/dev/null
    rm -rf -- "$d"
}
