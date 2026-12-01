#!/usr/bin/env bash
# Build and install Quickshell from source on the Pi.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

info "building Quickshell $QS_REF on $PI with $QS_JOBS jobs"
pi_put "$DEPLOY_DIR/pi/build-quickshell.sh" "$PI:/tmp/lounge-build-quickshell.sh"
pi_tty "QS_REPO='$QS_REPO' QS_REF='$QS_REF' QS_JOBS='$QS_JOBS' QS_CMAKE_OPTS='$QS_CMAKE_OPTS' bash /tmp/lounge-build-quickshell.sh"
ok "installed: $(pi_run 'quickshell --version 2>/dev/null | head -n1; cat ~/.lounge-quickshell.rev 2>/dev/null')"
