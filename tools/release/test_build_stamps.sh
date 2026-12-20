#!/bin/bash
# Stage staleness of the image build (unitotem/stamps.sh) and the stage ordering of build-unitotem.sh, with a stub in place of Docker.
# No Docker, no network, no root: the repository inputs are copied to a temporary tree and the heavy stage scripts are replaced by a recorder.
# Run: bash tools/release/test_build_stamps.sh   (exit 0: all checks pass)
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
FAILS=0; N=0
check() { N=$((N + 1)); if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1 (expected '$3', got '$2')"; FAILS=$((FAILS + 1)); fi; }

mktree() { # DIR: the inputs of the build copied from the repository, plus a local package set
    local d=$1
    mkdir -p "$d/deploy/script" "$d/tools" "$d/build/amd64" "$d/build/arm64" "$d/deploy/amd64" "$d/deploy/arm64"
    cp -r "$REPO/unitotem" "$d/unitotem"
    rm -rf -- "$d/unitotem/__pycache__" "$d/unitotem/ninitrd/__pycache__"
    cp "$REPO/Dockerfile.unitotem" "$REPO/Dockerfile.nbuild" "$REPO/build-unitotem.sh" "$d/"
    cp "$REPO/deploy/script/ota-engine.sh" "$d/deploy/script/"
    cp "$REPO/tools/pkglock.py" "$d/tools/"
    local a
    for a in amd64 arm64; do
        mkdir -p "$d/build/extra-debs/$a"
        for p in unitotem_1_all unitotem-manager_1_all unitotem-qt6_1_$a; do echo "$p" > "$d/build/extra-debs/$a/$p.deb"; done
    done
    echo "# lock" > "$d/unitotem/locks/amd64.lock"; echo "# lock" > "$d/unitotem/locks/arm64.lock"
}

# which_stale ARCH: the stages (of 0 1 1l 1b 2) whose output is missing or whose stamp differs
which_stale() {
    ( ARCH=$1; DIR=$D; source "$D/unitotem/stamps.sh"
      out=""; for s in 0 1 1l 1b 2; do stage_needed "$s" >/dev/null && out="$out $s"; done; echo "${out# }" )
}
# all_built ARCH: every artifact exists and every stamp is recorded
all_built() {
    ( ARCH=$1; DIR=$D; source "$D/unitotem/stamps.sh"
      mkdir -p "$D/build/$ARCH/recovery"
      for s in 0 1 1l 1b 2; do : > "$(stage_artifact "$s")"; stage_record "$s"; done )
}

D="$T/repo"; mktree "$D"
export NATIVE_BUILD=0; unset FORCE_STAGE AB_LAYOUT UNITOTEM_HOSTNAME UNITOTEM_LOCALE UNITOTEM_TIMEZONE RELEASE MIRROR NATIVE_INITRD

echo "--- stage selection by content (amd64)"
check "nothing built: every stage runs" "$(which_stale amd64)" "0 1 1l 1b 2"
all_built amd64
check "everything built: nothing runs" "$(which_stale amd64)" ""
touch "$D/unitotem/stage1-packages.sh" "$D/unitotem/files/ota-hook" "$D/deploy/script/ota-engine.sh"
check "touched files (same content, new mtime): nothing runs" "$(which_stale amd64)" ""

echo x >> "$D/build/extra-debs/amd64/unitotem-manager_1_all.deb"
check "a local package changed: layer, recovery, configuration" "$(which_stale amd64)" "1l 1b 2"
all_built amd64
echo x >> "$D/unitotem/files/ota-initrd.list"
check "the OTA initrd list changed: layer, recovery, configuration (base kept)" "$(which_stale amd64)" "1l 1b 2"
all_built amd64
echo x >> "$D/deploy/script/ota-engine.sh"
check "the OTA engine changed: layer, recovery, configuration (base kept)" "$(which_stale amd64)" "1l 1b 2"
all_built amd64
rm "$D/build/extra-debs/amd64/unitotem-qt6_1_amd64.deb"
check "a local package removed: layer, recovery, configuration" "$(which_stale amd64)" "1l 1b 2"
echo q > "$D/build/extra-debs/amd64/unitotem-qt6_1_amd64.deb"; all_built amd64
echo x >> "$D/unitotem/files/unitotem-motd"
check "another unitotem/files file changed: configuration only" "$(which_stale amd64)" "2"
all_built amd64
echo x >> "$D/unitotem/stage2-configure.sh"
check "stage2-configure.sh changed: configuration only" "$(which_stale amd64)" "2"
all_built amd64
echo x >> "$D/unitotem/stage1-recovery-initrd.sh"
check "stage1-recovery-initrd.sh changed: recovery only" "$(which_stale amd64)" "1b"
all_built amd64
echo x >> "$D/unitotem/stage3-image.sh"; echo x >> "$D/unitotem/verify-image.sh"
check "stage 3 and verify-image changed: no cached stage" "$(which_stale amd64)" ""
echo x >> "$D/unitotem/stage1-local.sh"
check "stage1-local.sh changed: layer, recovery, configuration" "$(which_stale amd64)" "1l 1b 2"
all_built amd64
echo x >> "$D/unitotem/stage1-packages.sh"
check "stage1-packages.sh changed: base and everything after" "$(which_stale amd64)" "1 1l 1b 2"
all_built amd64
echo x >> "$D/unitotem/locks/amd64.lock"
check "the package lock changed: base and everything after" "$(which_stale amd64)" "1 1l 1b 2"
all_built amd64
rm "$D/unitotem/locks/amd64.lock"
check "the package lock removed: base and everything after" "$(which_stale amd64)" "1 1l 1b 2"
echo "# lock" > "$D/unitotem/locks/amd64.lock"; all_built amd64
echo x >> "$D/unitotem/stage0-bootstrap.sh"
check "stage0-bootstrap.sh changed: every stage" "$(which_stale amd64)" "0 1 1l 1b 2"
all_built amd64
echo x >> "$D/unitotem/common.sh"
check "common.sh changed: every stage" "$(which_stale amd64)" "0 1 1l 1b 2"
all_built amd64

echo "--- environment values baked into a stage"
AB_LAYOUT=2 check "AB_LAYOUT differs: configuration only" "$(AB_LAYOUT=2 which_stale amd64)" "2"
check "UNITOTEM_LOCALE set: configuration only" "$(UNITOTEM_LOCALE=it_IT.UTF-8 which_stale amd64)" "2"
check "UNITOTEM_TIMEZONE set: configuration only" "$(UNITOTEM_TIMEZONE=Europe/Rome which_stale amd64)" "2"
check "RELEASE differs: every stage" "$(RELEASE=bookworm which_stale amd64)" "0 1 1l 1b 2"
check "NATIVE_INITRD=1: recovery only" "$(NATIVE_INITRD=1 which_stale amd64)" "1b"
check "AB_LAYOUT=1 equals the default: nothing runs" "$(AB_LAYOUT=1 which_stale amd64)" ""

echo "--- architectures are independent; native/ counts only for the native arm64 build"
check "arm64 has no stamps: every stage runs" "$(which_stale arm64)" "0 1 1l 1b 2"
all_built arm64
echo x >> "$D/build/extra-debs/arm64/unitotem_1_all.deb"
check "arm64 local package changed: layer, recovery, configuration" "$(which_stale arm64)" "1l 1b 2"
check "the arm64 package does not touch amd64" "$(which_stale amd64)" ""
all_built arm64
echo x >> "$D/unitotem/native/nb-install"
check "native/ changed, qemu build: nothing runs" "$(which_stale arm64)" ""
check "native arm64 build after a qemu build: every stage runs (another way to build the stages)" "$(NATIVE_BUILD=1 which_stale arm64)" "0 1 1l 1b 2"
check "NATIVE_BUILD=1 does not touch amd64" "$(NATIVE_BUILD=1 which_stale amd64)" ""

echo "--- FORCE_STAGE"
forced() { ( ARCH=amd64; DIR=$D; FORCE_STAGE=$1; source "$D/unitotem/stamps.sh"; out=""; for s in 0 1 1l 1b 2; do stage_forced "$s" && out="$out $s"; done; echo "${out# }" ); }
check "FORCE_STAGE=0" "$(forced 0)" "0 1 1l 1b 2"
check "FORCE_STAGE=1" "$(forced 1)" "1 1l 1b 2"
check "FORCE_STAGE=1l" "$(forced 1l)" "1l 1b 2"
check "FORCE_STAGE=local" "$(forced local)" "1l 1b 2"
check "FORCE_STAGE=1b" "$(forced 1b)" "1b"
check "FORCE_STAGE=2" "$(forced 2)" "2"
check "FORCE_STAGE unset" "$(forced '')" ""

echo "--- every file a stage script reads from /unitotem is a declared input"
# /unitotem/<path> words of the scripts, mapped to the repository path the Docker image copies them from, must lie under a declared input of the stage.
covered() { # STAGE-LIST SCRIPT
    local script=$2 word rel ok st miss=""
    for word in $(grep -oP '(?<![A-Za-z0-9_./-])/unitotem/[A-Za-z0-9_./-]*' "$REPO/unitotem/$script" | sort -u); do
        rel=${word#/}
        case "$rel" in
            unitotem/files/ota-engine.sh) rel=deploy/script/ota-engine.sh ;;
            unitotem/pkglock.py) rel=tools/pkglock.py ;;
            unitotem/native/overrides) rel=${rel} ;;
            unitotem/|unitotem/locks/|unitotem/stage1-local.sh) continue ;;   # the base script chains into the layer (a separate stage)
        esac
        ok=0
        for st in $1; do
            for inp in $(ARCH=arm64 NATIVE_BUILD=1 DIR=$D bash -c 'source "$DIR/unitotem/stamps.sh"; stage_inputs "$1"' _ "$st"); do
                inp=${inp%\*.deb}
                case "$rel" in "$inp"|"$inp"/*) ok=1 ;; esac
                case "$rel" in unitotem/locks/*) [ "$inp" = "unitotem/locks/amd64.lock" ] && ok=1 ;; esac
            done
        done
        [ "$ok" = 1 ] || miss="$miss $rel"
    done
    echo "${miss# }"
}
check "stage1-packages.sh reads no unitotem/files entry" "$(grep -c '/unitotem/files' "$REPO/unitotem/stage1-packages.sh")" "0"
check "stage 0 inputs cover stage0-bootstrap.sh" "$(covered 0 stage0-bootstrap.sh)" ""
check "stage 1 inputs cover stage1-packages.sh" "$(covered 1 stage1-packages.sh)" ""
check "stage 1l inputs cover stage1-local.sh" "$(covered 1l stage1-local.sh)" ""
check "stage 1b inputs cover stage1-recovery-initrd.sh" "$(covered 1b stage1-recovery-initrd.sh)" ""
check "stage 2 inputs cover stage2-configure.sh" "$(covered 2 stage2-configure.sh)" ""

echo "--- orchestrator with a Docker stub: stage order and skips (amd64, no lock gate)"
S="$T/stub"; mkdir -p "$S"
cat > "$S/docker" << 'EOF_STUB'
#!/bin/bash
# Records every call. `run` creates the outputs of the stage script named in its arguments, as the real stage would.
echo "$*" >> "$STUB_LOG"
[ "$1" = run ] || exit 0
build=""; deploy=""; script=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case "${args[$i]}" in
        -v) v=${args[$((i + 1))]}; case "$v" in *:/work) build=${v%:/work} ;; *:/deploy) deploy=${v%:/deploy} ;; esac ;;
        /unitotem/*.sh) script=${args[$i]} ;;
    esac
done
a=amd64
case "$script" in
    */stage0-bootstrap.sh) : > "$build/$a/stage0.tar.gz" ;;
    */stage1-packages.sh) : > "$build/$a/stage1-base.tar.gz"; [ "${STUB_FAIL_AFTER_BASE:-0}" = 1 ] || : > "$build/$a/stage1.tar.gz" ;;
    */stage1-local.sh) : > "$build/$a/stage1.tar.gz" ;;
    */stage1-recovery-initrd.sh) mkdir -p "$build/$a/recovery"; : > "$build/$a/recovery/recovery.manifest" ;;
    */stage2-configure.sh) : > "$build/$a/stage2.tar.gz" ;;
    */stage3-image.sh) : > "$deploy/$a/unitotem-test-$a.img.xz" ;;
esac
[ "${STUB_FAIL_AFTER_BASE:-0}" = 1 ] && [ "$script" = /unitotem/stage1-packages.sh ] && exit 1
exit 0
EOF_STUB
chmod +x "$S/docker"
export STUB_LOG="$T/docker.log"
O="$T/orch"; mktree "$O"
run_orch() { : > "$STUB_LOG"; ( cd "$O" && DOCKER="$S/docker" ARCHES=amd64 PKGLOCK=off PI_NATIVE_BUILD=0 "$@" bash ./build-unitotem.sh ) > "$T/orch.out" 2>&1; echo $?; }
stages() { grep -o '/unitotem/[a-z0-9-]*\.sh' "$STUB_LOG" | sed 's#/unitotem/##; s#\.sh$##' | tr '\n' ' ' | sed 's/ $//'; }
D=$O
check "first run exits 0" "$(run_orch env)" "0"
check "first run: stage 0, base+layer in one container, recovery, configuration, image" "$(stages)" "stage0-bootstrap stage1-packages stage1-recovery-initrd stage2-configure stage3-image"
check "second run exits 0" "$(run_orch env)" "0"
check "nothing changed: only the image stage runs" "$(stages)" "stage3-image"
echo x >> "$O/build/extra-debs/amd64/unitotem-manager_1_all.deb"
check "local package changed: exits 0" "$(run_orch env)" "0"
check "local package changed: layer only, then recovery, configuration, image" "$(stages)" "stage1-local stage1-recovery-initrd stage2-configure stage3-image"
echo x >> "$O/deploy/script/ota-engine.sh"
check "engine changed: exits 0" "$(run_orch env)" "0"
check "engine changed: layer, recovery, configuration, image (no base)" "$(stages)" "stage1-local stage1-recovery-initrd stage2-configure stage3-image"
echo x >> "$O/unitotem/files/unitotem-motd"
check "a configuration file changed: exits 0" "$(run_orch env)" "0"
check "a configuration file changed: configuration and image only" "$(stages)" "stage2-configure stage3-image"
check "FORCE_STAGE=1l: exits 0" "$(run_orch env FORCE_STAGE=1l)" "0"
check "FORCE_STAGE=1l: layer, recovery, configuration, image" "$(stages)" "stage1-local stage1-recovery-initrd stage2-configure stage3-image"
check "FORCE_STAGE=1: exits 0" "$(run_orch env FORCE_STAGE=1)" "0"
check "FORCE_STAGE=1: base+layer, recovery, configuration, image (stage 0 kept)" "$(stages)" "stage1-packages stage1-recovery-initrd stage2-configure stage3-image"
echo x >> "$O/unitotem/stage1-packages.sh"
check "base script changed: exits 0" "$(run_orch env)" "0"
check "base script changed: base+layer and everything after" "$(stages)" "stage1-packages stage1-recovery-initrd stage2-configure stage3-image"
check "stage timings are printed" "$(grep -c 'Stage 3: done in' "$T/orch.out")" "1"
echo x >> "$O/unitotem/stage1-packages.sh"
check "failure after the base is written: exits 1" "$(run_orch env STUB_FAIL_AFTER_BASE=1)" "1"
check "the retry starts at the layer, not at the base" "$( ( run_orch env ) >/dev/null; stages)" "stage1-local stage1-recovery-initrd stage2-configure stage3-image"

echo "--- syntax"
for f in build-unitotem.sh unitotem/stamps.sh unitotem/stage1-packages.sh unitotem/stage1-local.sh unitotem/stage1-lib.sh unitotem/common.sh unitotem/stage3-image.sh; do
    bash -n "$REPO/$f" 2>/dev/null; check "bash -n $f" "$?" "0"
done

echo "--- $N checks, $FAILS failed"
[ "$FAILS" = 0 ]
