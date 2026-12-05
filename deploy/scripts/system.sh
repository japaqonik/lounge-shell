#!/usr/bin/env bash
# Deploy labwc config, the systemd user service and helper scripts to the Pi.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

P="$DEPLOY_DIR/pi"
info "deploying system files to $PI"
pi_run 'mkdir -p ~/.config/labwc ~/.config/systemd/user ~/.local/bin ~/.config/lounge ~/.config/qt6ct ~/Videos'
rsync -a "$P/labwc/" "$PI:.config/labwc/"
rsync -a "$P/systemd/lounge.service" "$PI:.config/systemd/user/lounge.service"
rsync -a --chmod=F755 "$P/bin/" "$PI:.local/bin/"
rsync -a "$P/qt6ct/qt6ct.conf" "$PI:.config/qt6ct/qt6ct.conf"

pi_run 'systemctl --user daemon-reload'
ok "files installed, systemd reloaded"

# Reload rc.xml in a running labwc (autostart changes need `make session`).
if pi_gui 'pgrep -x labwc >/dev/null'; then
    if pi_gui 'labwc --reconfigure' 2>/dev/null || pi_run 'pkill -HUP -x labwc'; then
        ok "labwc reconfigured"
    else
        fail "could not reconfigure labwc"
    fi
else
    info "labwc not running (will pick up config on next session)"
fi
