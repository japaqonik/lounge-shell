#!/usr/bin/env bash
# Single-instance lock test over the `app` IPC target.
#
#   QS_CMD="quickshell -c lounge" LOUNGE_TOGGLE_FAKE=1 ipc-lock.sh   (on the Pi)
#   tests/run-headless.sh tests/ipc-lock.sh                         (locally)
#
# LOUNGE_TOGGLE_FAKE=1 temporarily enables dev.fakeApps in settings.json and
# restores the original file afterwards.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/lib.sh"

: "${QS_CMD:?set QS_CMD, e.g. 'quickshell -c lounge'}"
ipc() { $QS_CMD ipc call app "$@" 2>&1; }
is_idle() { [ "$(ipc status)" = "idle" ]; }

if [ "${LOUNGE_TOGGLE_FAKE:-}" = "1" ]; then
    SETTINGS="${LOUNGE_SETTINGS:-$HOME/.config/lounge/settings.json}"
    BACKUP="$(mktemp)"
    had_file=0
    if [ -f "$SETTINGS" ]; then cp "$SETTINGS" "$BACKUP"; had_file=1; fi
    restore() {
        if [ "$had_file" = 1 ]; then cp "$BACKUP" "$SETTINGS"; else rm -f "$SETTINGS"; fi
        rm -f "$BACKUP"
    }
    trap restore EXIT
    mkdir -p "$(dirname "$SETTINGS")"
    { [ "$had_file" = 1 ] && cat "$BACKUP" || echo '{}'; } | jq '.dev.fakeApps = true' >"$SETTINGS.tmp" \
        && mv "$SETTINGS.tmp" "$SETTINGS"
    sleep 1.5   # FileView watches the file and reloads it
fi

# Home hides the app; close ends it.
stop() { ipc home >/dev/null; ipc close >/dev/null; }

section "single-instance lock over IPC"
ipc home >/dev/null
wait_for 5 is_idle
assert_eq "idle" "$(ipc status)" "1. idle after home"
assert_eq "true" "$(ipc launch fake 30)" "2. first launch → true"
assert_eq "false" "$(ipc launch fake 30)" "3. second launch → false"
assert_eq "running:fake" "$(ipc status)" "4. status running:fake"
wait_for 3 bash -c 'lounge-status | grep -q running'
lounge-run other sleep 1 >/dev/null 2>&1
assert_eq 99 $? "5. lounge-run outside the launcher → 99 (lock held)"
assert_eq "false" "$(ipc launch vlc /tmp/x.mkv)" "   other app while busy → false"
ipc home >/dev/null
assert_eq "hidden:fake" "$(ipc status)" "   Home hides it"
ipc close >/dev/null
wait_for 5 is_idle
assert_eq "idle" "$(ipc status)" "6. idle after home"
assert_eq "idle" "$(lounge-status)" "   helper status idle too"

section "rapid repeated launches"
results=""
for _ in 1 2 3 4 5; do results+="$(ipc launch fake 30) "; done
assert_eq "true false false false false " "$results" "only the first of 5 rapid launches succeeds"
stop
wait_for 5 is_idle
assert_eq "idle" "$(ipc status)" "idle after home"

section "app exits by itself"
assert_eq "true" "$(ipc launch fake 1)" "launch fake 1"
wait_for 5 is_idle
assert_eq "idle" "$(ipc status)" "idle after the app finished"

section "unknown app"
assert_eq "false" "$(ipc launch nosuchapp x)" "unknown app id → false"

summary
