# shellcheck shell=bash
# Runs on the Pi (copied there by deploy/scripts/tour.sh): helpers for
# screenshot tours. They drive the launcher through the `dev` IPC target and
# take grim screenshots of the whole screen (apps included).
export XDG_RUNTIME_DIR="/run/user/$(id -u)" WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
QS="quickshell -c ${QS_CONFIG:-lounge}"
OUT=/tmp/lounge-tour
rm -rf "$OUT"
mkdir -p "$OUT"
: >"$OUT/labels"
n=0

ipc() { $QS ipc call "$@"; }
# Key actions (up, down, accept, back, ...), then a short settle time.
act() { for a in "$@"; do ipc dev action "$a" >/dev/null; done; sleep 0.4; }
q() { ipc dev state | jq -r "$1"; }
status() { ipc app status; }
# Home key, then Close for an app left in the background; waits for it to close.
home() { ipc app home >/dev/null; ipc app close >/dev/null; sleep 1.5; }
# Waits until the file browser shows folder $1 (loaded).
ready() {
    for _ in $(seq 50); do
        [ "$(q .files.loading)" = false ] && [ "$(q .files.dir)" = "$1" ] && return 0
        sleep 0.1
    done
    echo "timeout waiting for folder $1 (at $(q .files.dir))" >&2
}
# Stops the tour when the launcher is not in view $1 (avoids running keys
# against the wrong screen, e.g. starting the browser from the menu).
need_view() {
    [ "$(q .view)" = "$1" ] && return 0
    echo "ABORT: expected view $1, got $(q .view) ($(status))" >&2
    ipc app home >/dev/null
    ipc app close >/dev/null
    exit 1
}
# shot <label> [delay]: screenshot at half size after `delay` seconds.
shot() {
    sleep "${2:-0.6}"
    n=$((n + 1))
    local f
    f=$(printf "%02d" "$n")
    grim -s 0.5 "$OUT/$f.png"
    echo "$f|$1" >>"$OUT/labels"
}
# Selects the entry named $1 in the current folder.
goto() {
    local i c
    i=$(q ".files.names | index(\"$1\")")
    c=$(q .files.index)
    if [ "$i" = null ]; then echo "missing entry: $1" >&2; return 1; fi
    while [ "$c" -lt "$i" ]; do ipc dev action down >/dev/null; c=$((c + 1)); done
    while [ "$c" -gt "$i" ]; do ipc dev action up >/dev/null; c=$((c - 1)); done
    sleep 0.3
}
# Walks with the keys from / to the absolute folder $1.
open_path() {
    local p="" part parts
    IFS=/ read -ra parts <<<"${1#/}"
    for part in "${parts[@]}"; do
        goto "$part" || return 1
        act accept
        p="$p/$part"
        ready "$p"
    done
}
