#!/usr/bin/env bash
# Single-instance lock test over IPC on the Pi (enables fake apps temporarily).
set -uo pipefail
. "$(dirname "$0")/lib.sh"

info "IPC lock test on $PI"
pi_put "$REPO_ROOT/tests/lib.sh" "$REPO_ROOT/tests/ipc-lock.sh" "$PI:/tmp/"
pi_gui "mkdir -p /tmp/tests && mv /tmp/lib.sh /tmp/ipc-lock.sh /tmp/tests/ && \
    QS_CMD='quickshell -c $QS_CONFIG' LOUNGE_TOGGLE_FAKE=1 bash /tmp/tests/ipc-lock.sh"
rc=$?
pi_run 'rm -rf /tmp/tests'
exit "$rc"
