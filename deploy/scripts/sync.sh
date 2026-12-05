#!/usr/bin/env bash
# One-shot rsync of shell/ to ~/.config/quickshell/<QS_CONFIG>/ on the Pi.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

# Hot reload does not pick up .js changes: Quickshell 0.3.2 does not watch
# imported .js files, and Qt caches compiled .js modules per process, so even a
# reload keeps the old code. Restart the launcher when a .js file changed.
changes=$(rsync -az --delete --out-format='%n' \
    --exclude '.git' --exclude '*~' --exclude '.*.swp' --exclude '.#*' \
    --exclude '*.qmlc' --exclude '.qmlls.ini' \
    --rsync-path="mkdir -p ~/.config/quickshell/$QS_CONFIG && rsync" \
    "$REPO_ROOT/shell/" "$PI:.config/quickshell/$QS_CONFIG/")
if grep -q '\.js$' <<<"$changes"; then
    pi_run 'systemctl --user restart lounge.service'
    echo "synced $(date +%T) (.js changed: launcher restarted)"
else
    echo "synced $(date +%T)"
fi
