#!/bin/bash
# Runs one command on a board over the repository's ssh helpers (deploy/script/lib.sh): no prompt, no askpass, no sudo.
#   OTA_PASSWORD=... tools/decode-bench/ssh-run.sh USER@HOST COMMAND...
HERE=$(cd "$(dirname "$0")" && pwd)
export OTA_AUTH=password
# shellcheck source=../../deploy/script/lib.sh
. "$HERE/../../deploy/script/lib.sh"
TARGET_USERHOST=${1:?usage: ssh-run.sh USER@HOST COMMAND...}; shift
_sshpass ssh -n "${SSH_OPTS[@]}" "$TARGET_USERHOST" "$@"
