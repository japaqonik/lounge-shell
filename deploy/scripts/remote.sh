#!/usr/bin/env bash
# Small remote commands: logs, restart, session, stop-app, keys, ssh, shot.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

cmd="${1:-}"
case "$cmd" in
    logs)
        pi_tty 'journalctl --user -u lounge.service -f -n 100 --no-hostname'
        ;;
    restart)
        pi_run 'systemctl --user restart lounge.service; sleep 1; printf "lounge.service: "; systemctl --user is-active lounge.service'
        ;;
    session)
        info "killing labwc; tty1 autologin will start a new session"
        pi_run 'pkill -x labwc || true'
        ;;
    stop-app)
        pi_gui "quickshell -c '$QS_CONFIG' ipc call app home; quickshell -c '$QS_CONFIG' ipc call app close"
        ;;
    keys)
        info "press keys on the remote, Ctrl+C to stop"
        pi_tty 'sudo libinput debug-events --show-keycodes'
        ;;
    ssh)
        pi_tty
        ;;
    shot)
        name="shot-$(date +%Y%m%d-%H%M%S).png"
        pi_gui "grim /tmp/lounge-shot.png"
        scp -q "${SSH_OPTS[@]}" "$PI:/tmp/lounge-shot.png" "$REPO_ROOT/$name"
        pi_run 'rm -f /tmp/lounge-shot.png'
        ok "$name"
        ;;
    *)
        die "usage: remote.sh {logs|restart|session|stop-app|keys|ssh|shot}"
        ;;
esac
