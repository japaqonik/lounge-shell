#!/usr/bin/env bash
# Sync shell/ to the Pi on every change. Quickshell hot-reloads QML by itself;
# sync.sh restarts the launcher when a .js file changed.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

command -v inotifywait >/dev/null || die "inotifywait not found (install inotify-tools)"

SYNC="$(dirname "$0")/sync.sh"
info "initial sync"
"$SYNC" || fail "sync failed (continuing)"

info "watching $REPO_ROOT/shell (Ctrl+C to stop)"
inotifywait -q -m -r -e close_write,create,delete,move --format '%w%f' "$REPO_ROOT/shell" |
while read -r _changed; do
    # Debounce: swallow the burst of events an editor save produces.
    while read -r -t 0.15 _more; do :; done
    "$SYNC" || fail "sync failed (continuing)"
done
