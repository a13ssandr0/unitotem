#!/bin/bash
# Privilege handling of the deploy host scripts: remote-deploy.sh needs no root (the image is read in user space by image-lib.sh and
# image-slice.py: no loop device, no mount, no sudo). Static checks and --help only; no host is contacted.
#   tools/release/test_remote_deploy_root.sh
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$DIR/deploy/script"
ok=0; fail=0
check() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok=$((ok + 1)); echo "PASS: $n"; else fail=$((fail + 1)); echo "FAIL: $n"; fi; }
code() { grep -v -E '^[[:space:]]*#' "$1"; }   # a file without its comment lines
for s in remote-deploy.sh make-preboot-image.sh; do
    check "$s --help prints the usage" bash -c "bash $S/$s --help | grep -q -i usage"
done
check "remote-deploy.sh with no arguments prints the usage" bash -c "bash $S/remote-deploy.sh 2>&1 | grep -q Usage"
check "remote-deploy.sh does not call sudo on the host" bash -c "! grep -v -E '^[[:space:]]*#' $S/remote-deploy.sh | grep -E '(^|[^a-z_])sudo env|exec sudo|reexec_as_root|id -u' "
check "remote-deploy.sh does not require losetup" bash -c "! grep -v -E '^[[:space:]]*#' $S/remote-deploy.sh | grep -q losetup"
check "image-lib.sh uses no loop device, mount or blockdev" bash -c "! grep -v -E '^[[:space:]]*#' $S/image-lib.sh | grep -E '(^|[^a-z_])(losetup|mount|umount|blockdev|udevadm)( |$)'"
check "image-slice.py exists and compiles" python3 -I -c "import ast,sys; ast.parse(open('$S/image-slice.py').read())"
echo "$ok passed, $fail failed"; [ "$fail" = 0 ]
