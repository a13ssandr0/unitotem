#!/bin/bash
# Stage staleness by content, sourced by build-unitotem.sh (host side). Needs DIR (repository root) and ARCH.
#
# Each stage has a hash of everything it reads (files, directories, the environment values it bakes in) and the hash of the stage before it.
# A stage tarball is current when its stamp file (build/<arch>/stage<S>.stamp) holds the hash computed now. A touched file or a fresh
# checkout changes no hash; a change of any input does, and so do the hashes of every later stage.
#
# Stages: 0 bootstrap, 1 base (archive packages, stage1-packages.sh), 1l local layer (own packages, OTA payload, removals, lock check:
# stage1-local.sh), 1b recovery kernel and initrd, 2 configuration. Stage 3 always runs.

# stage_prev S: the stage whose output S reads.
stage_prev() {
    case "$1" in
        1) echo 0 ;;
        1l) echo 1 ;;
        1b|2) echo 1l ;;
        *) echo "" ;;
    esac
}

# stage_artifact S: file that exists when stage S has run.
stage_artifact() {
    case "$1" in
        0) echo "${DIR}/build/${ARCH}/stage0.tar.gz" ;;
        1) echo "${DIR}/build/${ARCH}/stage1-base.tar.gz" ;;
        1l) echo "${DIR}/build/${ARCH}/stage1.tar.gz" ;;
        1b) echo "${DIR}/build/${ARCH}/recovery/recovery.manifest" ;;
        2) echo "${DIR}/build/${ARCH}/stage2.tar.gz" ;;
    esac
}

stage_stamp() {
    case "$1" in
        1b) echo "${DIR}/build/${ARCH}/recovery/stage1b.stamp" ;;
        *) echo "${DIR}/build/${ARCH}/stage$1.stamp" ;;
    esac
}

# stage_inputs S: paths (relative to DIR) that stage S reads; a directory stands for its files. native/ counts only for the native arm64 build.
stage_inputs() {
    local common="unitotem/common.sh Dockerfile.unitotem" native=""
    if [ "${NATIVE_BUILD:-0}" = 1 ] && [ "${ARCH}" = arm64 ]; then native="unitotem/native Dockerfile.nbuild"; fi
    local ota="deploy/script/ota-engine.sh unitotem/files/ota-hook unitotem/files/ota-initrd.list"
    case "$1" in
        0) echo "unitotem/stage0-bootstrap.sh $common $native" ;;
        1) echo "unitotem/stage1-packages.sh unitotem/stage1-lib.sh tools/pkglock.py unitotem/locks/${ARCH}.lock $common $native" ;;
        1l) echo "unitotem/stage1-local.sh unitotem/stage1-lib.sh tools/pkglock.py unitotem/locks/${ARCH}.lock $ota build/extra-debs/${ARCH}/*.deb $common $native" ;;
        1b) echo "unitotem/stage1-recovery-initrd.sh unitotem/build-recovery-initrd.sh unitotem/build-recovery-initrd.py unitotem/ninitrd unitotem/files/ota-recovery-init-premount $ota $common" ;;
        2) echo "unitotem/stage2-configure.sh unitotem/files deploy/script/ota-engine.sh unitotem/build-recovery-initrd.py unitotem/ninitrd unitotem/slim-initramfs.py $common $native" ;;
    esac
}

# stage_env S: the environment values baked into stage S (KEY=value lines).
stage_env() {
    echo "ARCH=${ARCH}"
    # NATIVE_BUILD applies to arm64 only (common.sh)
    if [ "${NATIVE_BUILD:-0}" = 1 ] && [ "${ARCH}" = arm64 ]; then echo "NATIVE_BUILD=1"; else echo "NATIVE_BUILD=0"; fi
    case "$1" in
        0|1) echo "RELEASE=${RELEASE:-}"; echo "MIRROR=${MIRROR:-}" ;;
        1l) echo "RELEASE=${RELEASE:-}" ;;
        1b) echo "NATIVE_INITRD=${NATIVE_INITRD:-0}" ;;
        2) echo "AB_LAYOUT=${AB_LAYOUT:-1}"; echo "UNITOTEM_HOSTNAME=${UNITOTEM_HOSTNAME:-}"
           echo "UNITOTEM_LOCALE=${UNITOTEM_LOCALE:-}"; echo "UNITOTEM_TIMEZONE=${UNITOTEM_TIMEZONE:-}" ;;
    esac
}

# stage_files S: one line per input file "<sha256>  <path>" (MISSING for a named file that does not exist), sorted by path.
stage_files() {
    local p f inputs
    read -ra inputs <<< "$(stage_inputs "$1")"
    for p in "${inputs[@]}"; do
        # an entry may be a glob (build/extra-debs/<arch>/*.deb): expanded below, never against the current directory
        if [ -d "${DIR}/${p}" ]; then
            find "${DIR}/${p}" -type f -not -path '*/__pycache__/*' -not -name '*.pyc' -print0 | sort -z | while IFS= read -r -d '' f; do
                printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "${f#"${DIR}"/}"
            done
        elif compgen -G "${DIR}/${p}" >/dev/null; then
            for f in "${DIR}"/${p}; do printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "${f#"${DIR}"/}"; done
        else
            printf 'MISSING  %s\n' "$p"
        fi
    done | LC_ALL=C sort -k2
}

# stage_hash S: the hash of stage S: its inputs, its environment values and the hash of the stage before it.
stage_hash() {
    local prev; prev=$(stage_prev "$1")
    { echo "stage $1"; stage_env "$1"; stage_files "$1"; [ -z "$prev" ] || echo "prev $(stage_hash "$prev")"; } | sha256sum | cut -d' ' -f1
}

# stage_current S: the artifact exists and its stamp is the hash of the inputs now.
stage_current() {
    local art stamp
    art=$(stage_artifact "$1"); stamp=$(stage_stamp "$1")
    [ -e "$art" ] && [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$(stage_hash "$1")" ]
}

# stage_record S [HASH]: written after a successful run (HASH: computed before the run).
stage_record() {
    mkdir -p "$(dirname "$(stage_stamp "$1")")"
    printf '%s\n' "${2:-$(stage_hash "$1")}" > "$(stage_stamp "$1")"
}

# stage_invalidate S...: the stamps of the stages that read the output of a stage that just ran (their tarballs stay until rebuilt).
stage_invalidate() {
    local s
    for s in "$@"; do rm -f -- "$(stage_stamp "$s")"; done
}

# stage_forced S: FORCE_STAGE (0 all, 1 base and everything after, 1l local layer and after, 1b, 2) names this stage.
stage_forced() {
    case "${FORCE_STAGE:-}" in
        '') return 1 ;;
        0) return 0 ;;
        1) case "$1" in 1|1l|1b|2) return 0 ;; esac ;;
        1l|local) case "$1" in 1l|1b|2) return 0 ;; esac ;;
        1b) [ "$1" = 1b ] && return 0 ;;
        2) [ "$1" = 2 ] && return 0 ;;
    esac
    return 1
}

# stage_needed S: 0 when stage S must run (forced, artifact missing, or stamp differs); prints the reason.
stage_needed() {
    local label="[${ARCH}] Stage $1"
    if stage_forced "$1"; then echo "${label}: forced rebuild"; return 0; fi
    local art; art=$(stage_artifact "$1")
    if [ ! -e "$art" ]; then echo "${label}: rebuild (no ${art#"${DIR}"/})"; return 0; fi
    if ! stage_current "$1"; then echo "${label}: rebuild (inputs changed since the cached output)"; return 0; fi
    echo "${label}: skipping (output exists and its inputs are unchanged)"
    return 1
}
