#!/usr/bin/env bash
# Headless UI test through the dev IPC target. Run via tests/run-headless.sh,
# which provides the fixture tree in $LOUNGE_TEST_TMP and QS_CMD.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/lib.sh"

: "${QS_CMD:?}" "${LOUNGE_TEST_TMP:?run through tests/run-headless.sh}"
SHOTS="${LOUNGE_SHOTS:-$(cd "$HERE/.." && pwd)/.local/shots}"
mkdir -p "$SHOTS"
V="$LOUNGE_TEST_TMP/videos"

act() { for a in "$@"; do $QS_CMD ipc call dev action "$a" >/dev/null; done; sleep 0.15; }
state() { $QS_CMD ipc call dev state; }
q() { state | jq -r "$1"; }
shot() { $QS_CMD ipc call dev shot "$SHOTS/$1.png" >/dev/null; sleep 0.4; }
is_idle() { [ "$($QS_CMD ipc call app status)" = "idle" ]; }
view_is() { [ "$(q .view)" = "$1" ]; }
files_ready() { [ "$(q .files.loading)" = "false" ] && [ "$(q .files.dir)" = "$1" ]; }

# ---------------------------------------------------------------------------
section "main menu"
wait_for 5 view_is menu
assert_eq "menu" "$(q .view)" "starts on the main menu"
assert_eq "tiles:browser" "$(q '.menu.zone + ":" + .menu.selected')" "first tile selected"
shot 01-menu
act right
assert_eq "files" "$(q .menu.selected)" "Right → Files tile"
act right
assert_eq "files" "$(q .menu.selected)" "Right at the end stays"
act up
assert_eq "corner:settings" "$(q '.menu.zone + ":" + .menu.selected')" "Up → corner, Settings"
act right
assert_eq "power" "$(q .menu.selected)" "Right → Power"
shot 02-menu-corner
act down
assert_eq "tiles:files" "$(q '.menu.zone + ":" + .menu.selected')" "Down → back to the last tile"
act up
assert_eq "power" "$(q .menu.selected)" "Up again restores the last corner icon"
act down back
assert_eq "menu" "$(q .view)" "Back on the main menu does nothing"

# ---------------------------------------------------------------------------
section "power dialog"
act up accept
assert_eq "true" "$(q .power)" "Power opens the dialog"
assert_eq "0" "$(q .powerIndex)" "Cancel is selected by default"
shot 03-power
act right right right
assert_eq "2" "$(q .powerIndex)" "Right moves to Power off and stops"
act back
assert_eq "false:cancel" "$(q '(.power|tostring) + ":" + .powerLast')" "Back cancels"
act accept right accept
assert_eq "reboot" "$(q .powerLast)" "Restart runs the (dev: no-op) reboot command"
act down

# ---------------------------------------------------------------------------
section "mouse buttons"
click() { $QS_CMD ipc call dev click "$1"; sleep 0.15; }
act up
assert_eq "ok" "$(click MouseLeft)" "MouseLeft is mapped"
assert_eq "true" "$(q .power)" "MouseLeft = accept on the highlighted icon (Power)"
assert_eq "ok" "$(click MouseRight)" "MouseRight is mapped"
assert_eq "false:cancel" "$(q '(.power|tostring) + ":" + .powerLast')" "MouseRight = back (cancels the dialog)"
assert_eq "ignored" "$(click MouseMiddle)" "unmapped button is ignored"
assert_eq "unknown" "$(click Bogus)" "unknown button name is rejected"
act down
assert_eq "tiles:files" "$(q '.menu.zone + ":" + .menu.selected')" "state unchanged after clicks"

# ---------------------------------------------------------------------------
section "file browser"
act accept
assert_eq "files" "$(q .view)" "Enter on Files opens the browser"
wait_for 5 files_ready "$V"
assert_eq "$V" "$(q .files.dir)" "starts in the start directory"
# Rows: .., [U] USB Stick, Empty, Movies, Series, intro.webm
assert_eq "6" "$(q .files.count)" "lists .., USB, 3 dirs, 1 video (no txt, no hidden)"
assert_eq "USB Stick:usb" "$(q '.files.selected + ":" + .files.kind')" "first row after .. is the USB mount"
shot 04-files-root
act down down
assert_eq "Movies" "$(q .files.selected)" "dirs sorted case-insensitively"
act accept
wait_for 5 files_ready "$V/Movies"
assert_eq "4" "$(q .files.count)" "Movies: .. + 3 videos (case-insensitive extensions)"
assert_eq "alpha.mkv" "$(q .files.selected)" "first entry selected"
act down
assert_eq "Beta.MP4" "$(q .files.selected)" "case-insensitive sort"
act down
assert_eq "zażółć gęślą.mkv" "$(q .files.selected)" "unicode name"
shot 05-files-movies

# Launch the (fake) player and come back to the same selection.
act accept
assert_eq "running:vlc" "$($QS_CMD ipc call app status)" "Enter on a video starts the player"
shot 06-running
act down accept
assert_eq "running:vlc" "$($QS_CMD ipc call app status)" "keys are ignored while the app runs"
wait_for 6 is_idle
assert_eq "idle" "$($QS_CMD ipc call app status)" "player finished"
assert_eq "files" "$(q .view)" "back in the file browser"
assert_eq "$V/Movies:zażółć gęślą.mkv" "$(q '.files.dir + ":" + .files.selected')" "same directory and selection after playback"
act accept
assert_eq "idle" "$($QS_CMD ipc call app status)" "Enter right after the app exits is debounced"
sleep 0.4

# Home while playing: stops the app, keeps the view.
LOUNGE_FAKE_PLAY=30 act accept
act accept
assert_eq "running:vlc" "$($QS_CMD ipc call app status)" "second playback started"
$QS_CMD ipc call app home >/dev/null
wait_for 5 is_idle
assert_eq "idle" "$($QS_CMD ipc call app status)" "Home stops the player"
assert_eq "files:zażółć gęślą.mkv" "$(q '.view + ":" + .files.selected')" "view and selection kept after Home"

act back
wait_for 5 files_ready "$V"
assert_eq "Movies" "$(q .files.selected)" "Back → parent with Movies selected"
act down accept
wait_for 5 files_ready "$V/Series"
act accept
wait_for 5 files_ready "$V/Series/Season 1"
assert_eq "2" "$(q .files.depth)" "two levels deep"
act back back
wait_for 5 files_ready "$V"
assert_eq "Series" "$(q .files.selected)" "back at the start dir, Series remembered"
act up up up accept
wait_for 5 files_ready "$LOUNGE_TEST_TMP/media/USB Stick"
assert_eq "clips" "$(q .files.selected)" "USB mount opens"
act back
wait_for 5 files_ready "$V"
act up up up
assert_eq "..:up" "$(q '.files.selected + ":" + .files.kind')" "first row is .."
act accept
assert_eq "menu" "$(q .view)" ".. in the start directory returns to the menu"
act accept
wait_for 5 files_ready "$V"
assert_eq "..:files" "$(q '.files.selected + ":" + .view')" "reopening Files keeps the state"
act down down accept
wait_for 5 files_ready "$V/Empty"
shot 07-files-empty
assert_eq "1" "$(q .files.count)" "empty dir shows only .."
$QS_CMD ipc call app home >/dev/null
sleep 0.2
assert_eq "menu" "$(q .view)" "Home (no app) returns to the menu from the browser"

# ---------------------------------------------------------------------------
section "settings"
act up left accept
assert_eq "settings" "$(q .view)" "Settings opens"
shot 08-settings
act down down down down accept
assert_eq "accent" "$(q .settings.picker)" "accent picker opens"
act down accept
sleep 0.5
assert_eq "#4dd0a1" "$(q .accent)" "accent changes live"
assert_eq "#4dd0a1" "$(jq -r .theme.accent "$LOUNGE_SETTINGS")" "accent saved to settings.json"
assert_eq "$V" "$(jq -r .video.startDir "$LOUNGE_SETTINGS")" "other settings preserved"
act down accept down accept
sleep 0.5
assert_eq "1.2" "$(q .fontScale)" "font size Large applies"
shot 09-settings-large
act accept up accept
sleep 0.3

act up up accept
assert_eq "startUrl" "$(q .settings.picker)" "start page picker"
act down down accept
sleep 0.4
assert_eq "https://duckduckgo.com" "$(jq -r .browser.startUrl "$LOUNGE_SETTINGS")" "start page saved"

# Display scale: apply → confirm dialog → timeout reverts.
act up up accept
assert_eq "scale" "$(q .settings.picker)" "scale picker"
act up accept
sleep 0.5
assert_eq "true" "$(q .settings.confirm)" "confirmation dialog shown"
shot 10-confirm
sleep 3.5
assert_eq "false" "$(q .settings.confirm)" "dialog closes after the countdown"
assert_eq "null" "$(jq -r .display.scale "$LOUNGE_SETTINGS")" "timeout reverts (nothing saved)"
# Keep.
act accept up accept
sleep 0.5
act right accept
sleep 0.3
assert_eq "1.5" "$(jq -r .display.scale "$LOUNGE_SETTINGS")" "Keep saves the scale"

# Start directory via pick mode.
act down accept
sleep 0.5
assert_eq "startDir" "$(q .settings.picker)" "directory picker opens"
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.dirPicker.loading)\" = false ]"
assert_eq "[ Use this folder ]" "$(q .settings.dirPicker.selected)" "pick row selected"
shot 11-pick
act down down down accept
sleep 0.5
assert_eq "Movies" "$(q .settings.dirPicker.dir | xargs basename)" "entered Movies in pick mode"
assert_eq "[ Use this folder ]" "$(q .settings.dirPicker.selected)" "pick row selected in Movies"
act accept
sleep 0.4
assert_eq "$V/Movies" "$(jq -r .video.startDir "$LOUNGE_SETTINGS")" "start dir saved"
assert_eq "" "$(q .settings.picker)" "picker closed"

act down down down down accept
assert_eq "about" "$(q .settings.picker)" "About opens"
sleep 0.5
shot 12-about
act back back
assert_eq "menu" "$(q .view)" "Back leaves settings"

# ---------------------------------------------------------------------------
section "hot reload adoption"
assert_eq "true" "$($QS_CMD ipc call app launch fake 30)" "launch fake 30"
# Quickshell reloads only when the content changes (it compares hashes).
echo "// reload $(date +%s%N)" >>"$LOUNGE_TEST_TMP/shell/MainMenu.qml"
sleep 2.5
assert_eq "running:fake" "$($QS_CMD ipc call app status)" "after hot reload the running app is adopted"
assert_eq "running:fake" "$(lounge-status)" "the app survived the reload"
$QS_CMD ipc call app home >/dev/null
wait_for 5 is_idle
assert_eq "idle" "$($QS_CMD ipc call app status)" "Home stops the adopted app"

section "start failure"
cp "$LOUNGE_SETTINGS" "$LOUNGE_TEST_TMP/settings.bak"
jq '.apps[0].cmd = ["/nonexistent/browser"]' "$LOUNGE_TEST_TMP/settings.bak" >"$LOUNGE_SETTINGS"
sleep 1.5
act up down left left accept
sleep 0.8
assert_match "Could not start browser" "$(q .toast)" "failed start shows a toast"
assert_eq "idle" "$($QS_CMD ipc call app status)" "state stays idle"
cp "$LOUNGE_TEST_TMP/settings.bak" "$LOUNGE_SETTINGS"

echo "  screenshots: $SHOTS"
summary
