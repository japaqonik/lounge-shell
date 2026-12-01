#!/usr/bin/env bash
# Quick health check of the Pi. Exit 0 when every check passes.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

failed=0
check() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else fail "$name"; failed=1; fi
}

info "smoke test on $PI"
check "ssh connection" pi_run true
check "labwc running" pi_run 'pgrep -x labwc'
check "wayland socket" pi_run "test -S /run/user/\$(id -u)/$WAYLAND_DISPLAY_NAME"
check "lounge.service active" pi_run 'systemctl --user is-active --quiet lounge.service'
check "quickshell running" pi_run 'pgrep -x quickshell || pgrep -f "quickshell -c"'
check "no ERROR in log (2 min)" pi_run '! journalctl --user -u lounge.service --since "-2min" --no-pager -o cat | grep -q ERROR'

scale=$(pi_gui 'if wlr-randr --json >/dev/null 2>&1; then wlr-randr --json | jq -r "[.[]|select(.enabled)][0].scale"; else wlr-randr | awk "/Scale:/{print \$2; exit}"; fi' 2>/dev/null)
if awk -v a="$scale" -v b="$EXPECTED_SCALE" 'BEGIN { exit !(a != "" && a + 0 == b + 0) }'; then
    ok "output scale $scale"
else
    fail "output scale '${scale:-?}' (expected $EXPECTED_SCALE)"; failed=1
fi
check "screenshot" pi_gui 'grim /tmp/lounge-smoke.png && rm -f /tmp/lounge-smoke.png'

exit "$failed"
