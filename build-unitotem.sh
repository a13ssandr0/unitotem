#!/bin/bash
# NATIVE_INITRD=1 builds the recovery initrd on the host (unitotem/build-recovery-initrd.sh, no Docker); default 0.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${DIR}/unitotem/stamps.sh"

DOCKER="${DOCKER:-docker}"
ARCHES="${ARCHES:-amd64 arm64}"
FORCE_STAGE="${FORCE_STAGE:-}"   # 0, 1, 1l (local layer), 1b, 2: rebuild that stage and the ones after it (docs/system/build.md)

# Native arm64 build on a Raspberry Pi given by PI_HOST (user@host), when set and reachable. mkinitramfs (ldd in
# copy_exec) and package postinst/trigger scripts (ldconfig, depmod, systemctl)
# execute arm64 code, which qemu-aarch64 emulates slowly. The same stage
# scripts run natively on the Pi without that cost. See docs/system/build.md.
# PI_HOST needs the dev PC's SSH key installed for root on the Pi (key login only: no password is ever asked).
PI_HOST="${PI_HOST:-}"
PI_BUILD_BASE="${PI_BUILD_BASE:-/mnt/data/unitotem-native-build}"

# make-boot-tree.sh arguments (arm64), as paths inside the build container and on the native Pi: /work is build/, /unitotem the unitotem/ tree.
BOOT_TREE_ARGS=(--stage2 /work/arm64/stage2.tar.gz
    --recovery-vmlinuz /work/arm64/recovery/recovery-vmlinuz-arm64
    --recovery-initrd /work/arm64/recovery/recovery-initrd-arm64.img
    --recovery-manifest /work/arm64/recovery/recovery.manifest
    --engine /unitotem/files/ota-engine.sh
    --out /work/arm64/boot-tree)

# Key-only ssh: BatchMode and no askpass, so a missing key fails instead of prompting.
_pi_ssh() {
    SSH_ASKPASS_REQUIRE=never env -u DISPLAY -u SSH_ASKPASS \
        ssh -o BatchMode=yes -o PreferredAuthentications=publickey \
        -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null \
        "${PI_HOST}" "$@"
}
_pi_rsync() {
    SSH_ASKPASS_REQUIRE=never env -u DISPLAY -u SSH_ASKPASS \
        rsync -az -e "ssh -o BatchMode=yes -o PreferredAuthentications=publickey -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null" "$@"
}

probe_pi() {
    [ -n "${PI_HOST}" ] || return 1
    _pi_ssh -o ConnectTimeout=5 true 2>/dev/null
}

# Builds the arm64 images by running the unitotem/stageN-*.sh scripts directly
# on the Pi over SSH. Root is read-only on the Pi; the build tree lives on DATA
# (ample space) and /unitotem, /work (the build/ directory), /deploy are symlinks to it, the paths the
# stage scripts hardcode. Always runs the full stage0-3 pass (no should_run
# caching on this path).
# A stage 1 that ran without a lock leaves build/<arch>/<arch>.lock.new: it becomes the lock (commit it).
adopt_lock() {
    local f="${DIR}/build/${ARCH}/${ARCH}.lock.new"
    if [ -f "$f" ] && [ ! -f "${DIR}/unitotem/locks/${ARCH}.lock" ]; then
        mkdir -p "${DIR}/unitotem/locks"
        mv "$f" "${DIR}/unitotem/locks/${ARCH}.lock"
        echo "[${ARCH}] new package lock: unitotem/locks/${ARCH}.lock (commit it)"
    fi
}

build_natively_on_pi() {
    echo "[arm64] Pi reachable (${PI_HOST}): native build, no qemu emulation"

    # /var/lib/dpkg is a bind mount with its own flags, so it stays read-only
    # after remounting / and must be remounted separately; otherwise apt fails
    # with "Not using locking for read only lock file".
    # Root stays writable for the whole build (apt-get install writes to
    # /var/lib/dpkg, /usr, /etc) and returns to ro in a trap, however the
    # session ends.
    _pi_ssh "trap 'mount -o remount,ro / 2>/dev/null || true' EXIT; \
        mkdir -p '${PI_BUILD_BASE}/unitotem' '${PI_BUILD_BASE}/build' '${PI_BUILD_BASE}/deploy' '${PI_BUILD_BASE}/deploy-script' && \
        mount -o remount,rw / && \
        { mountpoint -q /var/lib/dpkg && mount -o remount,rw /var/lib/dpkg || true; } && \
        ln -sfn '${PI_BUILD_BASE}/unitotem' /unitotem && \
        ln -sfn '${PI_BUILD_BASE}/build' /work && \
        ln -sfn '${PI_BUILD_BASE}/deploy' /deploy" \
        || { echo "[arm64] cannot prepare the build tree on the Pi" >&2; return 1; }

    # An interrupted build leaves stage2's chroot bind mounts (proc, sys, dev)
    # inside the rootfs, and stage0's `rm -rf "${ROOTFS}"` then fails with
    # "Directory not empty". Unmount them, deepest first, lazily, best effort.
    _pi_ssh "awk -v b='${PI_BUILD_BASE}' 'index(\$2, b)==1 {print \$2}' /proc/mounts \
        | sort -r | xargs -r -n1 umount -lf" >/dev/null 2>&1 || true

    echo "[arm64] Syncing sources to the Pi..."
    _pi_rsync -r --delete "${DIR}/unitotem/" "${PI_HOST}:${PI_BUILD_BASE}/unitotem/"
    _pi_rsync "${DIR}/deploy/script/ota-engine.sh" "${PI_HOST}:${PI_BUILD_BASE}/unitotem/files/ota-engine.sh"
    _pi_rsync "${DIR}/deploy/script/make-preboot-image.sh" "${PI_HOST}:${PI_BUILD_BASE}/deploy-script/make-preboot-image.sh"
    _pi_rsync "${DIR}/tools/pkglock.py" "${PI_HOST}:${PI_BUILD_BASE}/unitotem/pkglock.py"
    # Locally supplied packages (build/extra-debs/<arch>/*.deb) - the manager package among them - are inputs of stage 1 and
    # must be on the Pi too; the arm64 manager package is generated there from the amd64 one.
    if [ -d "${DIR}/build/extra-debs" ]; then
        _pi_ssh "mkdir -p '${PI_BUILD_BASE}/build/extra-debs'" && \
            _pi_rsync -r --delete "${DIR}/build/extra-debs/" "${PI_HOST}:${PI_BUILD_BASE}/build/extra-debs/"
    fi

    # ROOTFS and IMG_MNT are moved off their container defaults: /tmp on the Pi
    # is a small nodev tmpfs, which debootstrap refuses, and /mnt is where DATA
    # is mounted, so mounting the image there would hide the build tree.
    local envvars="ARCH=arm64 ROOTFS='${PI_BUILD_BASE}/rootfs' IMG_MNT='${PI_BUILD_BASE}/imgmnt'"
    local var
    for var in RELEASE MIRROR UNITOTEM_HOSTNAME UNITOTEM_LOCALE UNITOTEM_TIMEZONE IMAGE_SIZE AB_LAYOUT ROOT_SLOT_SIZE RELEASE_VERSION IMG_DATE; do
        [ -n "${!var:-}" ] && envvars="${envvars} ${var}='${!var}'"
    done

    # One ssh session for the whole build: root must stay writable from
    # apt-get install to the last stage; a remount,ro in between would fail
    # later stages with "Read-only file system".
    _pi_ssh "set -e; \
        trap 'mount -o remount,ro / 2>/dev/null || true' EXIT; \
        mount -o remount,rw /; \
        { mountpoint -q /var/lib/dpkg && mount -o remount,rw /var/lib/dpkg; } || true; \
        apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
            debootstrap qemu-user-static dosfstools e2fsprogs gdisk parted kpartx util-linux \
            xz-utils pigz zstd curl ca-certificates wget gnupg2 rsync git partclone python3 \
            device-tree-compiler initramfs-tools-core cpio >/dev/null; \
        for s in stage0-bootstrap.sh stage1-packages.sh stage1-recovery-initrd.sh \
                 stage2-configure.sh; do \
            echo \"[arm64] (native) Running \$s...\"; \
            env ${envvars} bash /unitotem/\$s; \
        done; \
        echo '[arm64] (native) Assembling the boot tree...'; \
        mkdir -p /work/tmp && env ${envvars} TMPDIR=/work/tmp bash /unitotem/make-boot-tree.sh ${BOOT_TREE_ARGS[*]}; \
        echo '[arm64] (native) Running stage3-image.sh...'; \
        env ${envvars} bash /unitotem/stage3-image.sh; \
        echo '[arm64] (native) Writing the preboot card...'; \
        mkdir -p /work/tmp && env TMPDIR=/work/tmp bash '${PI_BUILD_BASE}/deploy-script/make-preboot-image.sh' --tree /work/arm64/boot-tree --out /deploy/arm64/unitotem-preboot-arm64.img" \
        || { echo "[arm64] native build failed on the Pi" >&2; return 1; }

    echo "[arm64] Fetching results from the Pi..."
    mkdir -p "${DIR}/build/arm64" "${DIR}/deploy/arm64"
    _pi_rsync "${PI_HOST}:${PI_BUILD_BASE}/build/arm64/" "${DIR}/build/arm64/"
    _pi_rsync "${PI_HOST}:${PI_BUILD_BASE}/deploy/arm64/" "${DIR}/deploy/arm64/"
    adopt_lock
    echo "[arm64] Native build complete."
}

# NATIVE_INITRD=1: the recovery kernel+initrd are built on the host by the python builder, which reads the stage 1
# rootfs without running its binaries. Output matches the Docker path: build/ARCH/recovery/.
native_recovery_initrd() {
    local stage1="${DIR}/build/${ARCH}/stage1.tar.gz"
    local out="${DIR}/build/${ARCH}/recovery"
    local work="${DIR}/build/${ARCH}/recovery-work"
    [ -f "${stage1}" ] || { echo "[${ARCH}] native recovery initrd needs build/${ARCH}/stage1.tar.gz" >&2; return 1; }
    mkdir -p "${out}" "${work}"
    echo "[${ARCH}] Building recovery (fallback) kernel+initrd on the host..."
    bash "${DIR}/unitotem/build-recovery-initrd.sh" --arch "${ARCH}" --stage1 "${stage1}" --out "${out}" \
        --engine "${DIR}/deploy/script/ota-engine.sh" --list "${DIR}/unitotem/files/ota-initrd.list" --work "${work}"
}

# NATIVE_BUILD=1 (arm64): stages 0-3 in the unitotem-nbuilder image (Dockerfile.nbuild) with the host dpkg/apt working on the target
# tree and the native initramfs builders; no binfmt, no qemu chroot (docs/system/build.md, Native arm64 build). Default 0.
NATIVE_BUILD="${NATIVE_BUILD:-0}"
NATIVE_INITRD="${NATIVE_INITRD:-0}"
if [ "${NATIVE_BUILD}" = 1 ]; then NATIVE_INITRD=1; PI_NATIVE_BUILD=0; fi

# ONLY_RECOVERY with NATIVE_INITRD=1 runs no Docker at all: skip the daemon check and the builder image.
if [ "${NATIVE_INITRD}" = 1 ] && [ -n "${ONLY_RECOVERY:-}" ]; then
    echo ">>> NATIVE_INITRD=1 ONLY_RECOVERY=1: Docker not used"
else
    if ! ${DOCKER} info >/dev/null 2>&1; then
        echo "Docker not available or not running" >&2
        exit 1
    fi

    if [ "${NATIVE_BUILD}" = 1 ] && [ "${ARCHES}" = arm64 ]; then
        echo ">>> NATIVE_BUILD=1: no binfmt handler is registered"
    else
        # Register QEMU binfmt for arm64 cross-compilation
        echo ">>> Setting up QEMU binfmt handlers..."
        ${DOCKER} run --rm --privileged tonistiigi/binfmt --install arm64 2>/dev/null \
            || ${DOCKER} run --rm --privileged multiarch/qemu-user-static --reset -p yes \
            || echo "Warning: could not register binfmt handlers (may already be registered)"
    fi

    # Build the builder image
    echo ">>> Building unitotem builder image..."
    ${DOCKER} build -f "${DIR}/Dockerfile.unitotem" -t unitotem-builder "${DIR}"
    if [ "${NATIVE_BUILD}" = 1 ]; then
        ${DOCKER} build -f "${DIR}/Dockerfile.nbuild" -t unitotem-nbuilder "${DIR}"
    fi
fi

mkdir -p "${DIR}/build" "${DIR}/deploy"

# The architectures share nothing (own build/<arch>, deploy/<arch>, apt cache subdirectory), so with more than one
# they are built side by side, each in a child of this script with its output prefixed. A sequential loop left the
# machine ~90% idle: most of a build is waiting on the network or on dpkg, and waiting overlaps well.
# BUILD_CHILD marks the children; ARCHES=<one> runs them through the ordinary loop below.
if [ -z "${BUILD_CHILD:-}" ] && [ "$(echo ${ARCHES} | wc -w)" -gt 1 ]; then
    declare -A CHILD_PID
    for a in ${ARCHES}; do
        BUILD_CHILD=1 ARCHES="$a" bash "${BASH_SOURCE[0]}" > >(sed -u "s/^/[$a] /") 2>&1 &
        CHILD_PID[$a]=$!
    done
    rc=0
    for a in "${!CHILD_PID[@]}"; do
        wait "${CHILD_PID[$a]}" || { echo "[$a] build FAILED" >&2; rc=1; }
    done
    [ "$rc" = 0 ] && echo "All builds complete." || echo "At least one build failed." >&2
    exit "$rc"
fi

for ARCH in ${ARCHES}; do
    echo ""
    echo "=================================================="
    echo "  Building for ARCH=${ARCH}"
    echo "=================================================="

    # Package lock gate: report what is newer than the locked versions. Security updates renew the lock: the old one is retired and this
    # build reinstalls every package from stage 1 at the current versions, freezing a new lock. Other updates are only reported.
    # PKGLOCK=off skips the gate; PKGLOCK_KEEP=1 keeps the lock whatever the check finds.
    if [ "${PKGLOCK:-on}" != off ] && [ -f "${DIR}/unitotem/locks/${ARCH}.lock" ]; then
        set +e
        python3 "${DIR}/tools/pkglock.py" check "${DIR}/unitotem/locks/${ARCH}.lock"
        gate=$?
        set -e
        if [ "$gate" = 20 ] && [ "${PKGLOCK_KEEP:-0}" != 1 ]; then
            echo "[${ARCH}] security updates found: renewing the package lock, this build starts from stage 1" >&2
            python3 "${DIR}/tools/pkglock.py" upgrade "${ARCH}"
            FORCE_STAGE=1
        elif [ "$gate" = 2 ]; then
            echo "[${ARCH}] warning: update check failed (network?): continuing with the locked versions" >&2
        fi
    elif [ "${PKGLOCK:-on}" != off ]; then
        echo "[${ARCH}] no package lock (unitotem/locks/${ARCH}.lock): this build freezes a new one"
    fi

    if [ "${ARCH}" = "arm64" ] && [ "${PI_NATIVE_BUILD:-1}" = 1 ] && probe_pi; then
        if build_natively_on_pi; then
            echo "[${ARCH}] Done (native build)! Image in: deploy/${ARCH}/"
            continue
        fi
        echo "[arm64] Native build failed, falling back to Docker+qemu-aarch64..." >&2
    fi

    mkdir -p "${DIR}/build/${ARCH}" "${DIR}/deploy/${ARCH}" "${DIR}/build/apt-cache" "${DIR}/unitotem/locks"

    BUILDER=unitotem-builder
    NB_OPTS=()
    if [ "${NATIVE_BUILD}" = 1 ] && [ "${ARCH}" = arm64 ]; then
        BUILDER=unitotem-nbuilder
        # top priority for the build container (project rule); no UniTotem service runs on a build PC
        NB_OPTS=(-e NATIVE_BUILD=1 --cpu-shares=8192 --blkio-weight=1000)
    fi
    RUN_OPTS=(
        --rm
        --privileged
        "${NB_OPTS[@]}"
        -v /dev:/dev
        -v "${DIR}/build:/work"
        -v "${DIR}/deploy:/deploy"
        -v "${DIR}/build/apt-cache:/aptcache"
        -v "${DIR}/unitotem/locks:/unitotem/locks:ro"
        -e "ARCH=${ARCH}"
    )

    # Pass through optional config overrides
    for VAR in RELEASE MIRROR UNITOTEM_HOSTNAME \
               UNITOTEM_LOCALE UNITOTEM_TIMEZONE IMAGE_SIZE AB_LAYOUT ROOT_SLOT_SIZE RELEASE_VERSION IMG_DATE XZ_LEVEL; do
        [ -n "${!VAR:-}" ] && RUN_OPTS+=(-e "${VAR}=${!VAR}")
    done

    # A stage reruns when its output is missing or the content hash of its inputs differs from the stamp written when it last ran
    # (unitotem/stamps.sh, docs/system/build.md). FORCE_STAGE forces a stage and the ones after it.
    # The old mtime rule was replaced: a fresh checkout or rsync touched every script and rebuilt everything.

    # run_timed LABEL CMD...: the command, then its duration (the per-stage figures of docs/system/build.md).
    run_timed() {
        local label=$1 t0=$SECONDS; shift
        "$@" || return $?
        echo "[${ARCH}] ${label}: done in $((SECONDS - t0)) s"
    }

    # ONLY_RECOVERY=1: only the recovery (fallback) kernel+initrd is rebuilt from the existing stage 1 tarball.
    if [ -n "${ONLY_RECOVERY:-}" ]; then
        [ -f "${DIR}/build/${ARCH}/stage1.tar.gz" ] || { echo "[${ARCH}] ONLY_RECOVERY needs build/${ARCH}/stage1.tar.gz" >&2; exit 1; }
        echo "[${ARCH}] Building only the recovery (fallback) kernel+initrd..."
        if [ "${NATIVE_INITRD}" = 1 ]; then
            native_recovery_initrd
        else
            ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage1-recovery-initrd.sh
        fi
        continue
    fi

    # Stage 0: Bootstrap
    if stage_needed 0; then
        H0=$(stage_hash 0); rm -f "$(stage_artifact 0)"; stage_invalidate 0 1 1l 1b 2
        echo "[${ARCH}] Stage 0: Bootstrap..."
        run_timed "Stage 0" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage0-bootstrap.sh
        stage_record 0 "$H0"
    fi

    # Stage 1: base (archive packages under the lock), then 1L: the local layer (own packages, OTA payload, removals, lock check).
    # A full run is one container: the base script continues into the layer in the same tree.
    if stage_needed 1; then
        H1=$(stage_hash 1); H1L=$(stage_hash 1l)
        rm -f "$(stage_artifact 1)" "$(stage_artifact 1l)"
        touch "${DIR}/build/${ARCH}/.stage1-started"
        echo "[${ARCH}] Stage 1: Installing packages..."
        stage_invalidate 1 1l 1b 2
        if ! run_timed "Stage 1 + 1L" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage1-packages.sh; then
            # a base finished in this run is kept: the next run starts at the layer
            [ "$(stage_artifact 1)" -nt "${DIR}/build/${ARCH}/.stage1-started" ] && stage_record 1 "$H1"
            exit 1
        fi
        stage_record 1 "$H1"; stage_record 1l "$H1L"
    elif stage_needed 1l; then
        H1L=$(stage_hash 1l); rm -f "$(stage_artifact 1l)"
        echo "[${ARCH}] Stage 1L: applying the local layer to the cached base..."
        stage_invalidate 1l 1b 2
        run_timed "Stage 1L" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage1-local.sh
        stage_record 1l "$H1L"
    fi

    # Stage 1b: recovery (OTA fallback) kernel+initrd, built from stage1 before stage2 adds the kiosk configuration. Rebuilt when its
    # inputs (stage 1 output, engine, hook, list, builder) changed or its artifacts are missing.
    if stage_needed 1b; then
        H1B=$(stage_hash 1b); stage_invalidate 1b
        echo "[${ARCH}] Stage 1b: Building recovery (fallback) kernel+initrd..."
        if [ "${NATIVE_INITRD}" = 1 ]; then
            run_timed "Stage 1b" native_recovery_initrd
        else
            run_timed "Stage 1b" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage1-recovery-initrd.sh
        fi
        stage_record 1b "$H1B"
    fi

    # Stage 2: Configure
    if stage_needed 2; then
        H2=$(stage_hash 2); rm -f "$(stage_artifact 2)"; stage_invalidate 2
        echo "[${ARCH}] Stage 2: Configuring system..."
        run_timed "Stage 2" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage2-configure.sh
        stage_record 2 "$H2"
    fi

    # Boot tree (arm64): the FIRMWARE files and the recovery set that the full image and the preboot card share.
    # Always rebuilt: it is cheap next to stage 3 and cannot be stale.
    if [ "${ARCH}" = arm64 ]; then
        echo "[arm64] Assembling the boot tree..."
        ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/make-boot-tree.sh "${BOOT_TREE_ARGS[@]}"
    fi

    # Stage 3: Create disk image (always runs to produce fresh image)
    echo "[${ARCH}] Stage 3: Creating disk image..."
    run_timed "Stage 3" ${DOCKER} run "${RUN_OPTS[@]}" "${BUILDER}" /unitotem/stage3-image.sh

    # Preboot card (arm64): written from the boot tree, the same files the full image carries on FIRMWARE.
    if [ "${ARCH}" = arm64 ]; then
        echo "[arm64] Writing the preboot card..."
        ${DOCKER} run "${RUN_OPTS[@]}" -v "${DIR}/deploy/script:/deploy-script:ro" "${BUILDER}" \
            bash /deploy-script/make-preboot-image.sh --tree /work/arm64/boot-tree --out /deploy/arm64/unitotem-preboot-arm64.img
    fi

    adopt_lock
    echo "[${ARCH}] Done! Image in: deploy/${ARCH}/"
done

echo ""
echo "All builds complete."
ls -lh "${DIR}/deploy"/*/*
