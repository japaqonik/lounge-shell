#!/usr/bin/env bash
# One-shot rsync of shell/ to ~/.config/quickshell/<QS_CONFIG>/ on the Pi.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

rsync -az --delete \
    --exclude '.git' --exclude '*~' --exclude '.*.swp' --exclude '.#*' \
    --exclude '*.qmlc' --exclude '.qmlls.ini' \
    --rsync-path="mkdir -p ~/.config/quickshell/$QS_CONFIG && rsync" \
    "$REPO_ROOT/shell/" "$PI:.config/quickshell/$QS_CONFIG/"
echo "synced $(date +%T)"
