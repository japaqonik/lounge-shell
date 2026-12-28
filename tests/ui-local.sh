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
status() { $QS_CMD ipc call app status; }
# Home hides the app; close ends it (the Close button on the menu).
stop_app() { $QS_CMD ipc call app home >/dev/null; $QS_CMD ipc call app close >/dev/null; wait_for 6 is_idle; }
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
sleep 0.4
assert_eq "true" "$(q .menu.centered)" "carousel: the selected tile moves to the middle"
act down
assert_eq "tiles" "$(q .menu.zone)" "Down without a background app does nothing"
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
names() { q '.files.names | join("|")'; }
# Moves the selection to the entry named $1.
down_to() {
    local i c
    i=$(q ".files.names | index(\"$1\")")
    c=$(q .files.index)
    while [ "$c" -lt "$i" ]; do act down; c=$((c + 1)); done
    while [ "$c" -gt "$i" ]; do act up; c=$((c - 1)); done
}
act accept
assert_eq "files" "$(q .view)" "Enter on Files opens the browser"
wait_for 5 files_ready "$V"
assert_eq "$V" "$(q .files.dir)" "starts in the start directory"
assert_eq "..|USB Stick|Empty|Movies|Series|cover.jpg|intro.webm|notes.txt" "$(names)" \
    "lists .., USB, folders, then every file (no hidden)"
assert_eq "USB Stick:usb" "$(q '.files.selected + ":" + .files.kind')" "first row after .. is the USB mount"
shot 04-files-root
act down down
assert_eq "Movies" "$(q .files.selected)" "dirs sorted case-insensitively"
act accept
wait_for 5 files_ready "$V/Movies"
assert_eq "..|alpha.mkv|Beta.MP4|zażółć gęślą.mkv" "$(names)" "Movies: case-insensitive sort and extensions"
assert_eq "alpha.mkv:video:true" "$(q '.files.selected + ":" + .files.type + ":" + (.files.openable|tostring)')" \
    "first entry selected, a video that can be opened"
act down down
assert_eq "zażółć gęślą.mkv" "$(q .files.selected)" "unicode name"
shot 05-files-movies

# Launch the (fake) player and come back to the same selection.
act accept
assert_eq "running:video" "$($QS_CMD ipc call app status)" "Enter on a video starts its program"
shot 06-running
act down accept
assert_eq "running:video" "$($QS_CMD ipc call app status)" "keys are ignored while the app runs"
wait_for 6 is_idle
assert_eq "idle" "$($QS_CMD ipc call app status)" "player finished"
assert_eq "files" "$(q .view)" "back in the file browser"
assert_eq "$V/Movies:zażółć gęślą.mkv" "$(q '.files.dir + ":" + .files.selected')" "same directory and selection after playback"
act accept
assert_eq "idle" "$($QS_CMD ipc call app status)" "Enter right after the app exits is debounced"
sleep 0.4

# Home while playing: pauses and hides the app, keeps the view.
# (the fake player plays for the seconds in this file, 2 by default)
echo 30 >"$LOUNGE_TEST_TMP/fake-play-seconds"
act accept
assert_eq "running:video" "$(status)" "second playback started"
pid1=$(cut -d' ' -f1 "$LOUNGE_RUNTIME_DIR/lounge.pid")
$QS_CMD ipc call app home >/dev/null
sleep 0.3
assert_eq "hidden:video" "$(status)" "Home hides the player (it keeps running)"
assert_match "--all-players pause" "$(cat "$FAKE_PLAYERCTL_LOG" 2>/dev/null)" "Home pauses media players"
assert_eq "files:zażółć gęślą.mkv" "$(q '.view + ":" + .files.selected')" "view and selection kept after Home"
act down
assert_eq "zażółć gęślą.mkv" "$(q .files.selected)" "the launcher takes the keys while the app is hidden"
act up
# Opening a file again starts the player anew (closes the hidden one first).
act accept
assert_eq "Closing video…" "$(q .toast)" "the hidden player is closed first"
wait_for 6 bash -c "[ \"\$($QS_CMD ipc call app status)\" = running:video ] && [ \"\$(cut -d' ' -f1 $LOUNGE_RUNTIME_DIR/lounge.pid)\" != $pid1 ]"
assert_eq "running:video" "$(status)" "then the file starts in a new player"
stop_app
assert_eq "idle" "$(status)" "Close ends the hidden player"
rm -f "$LOUNGE_TEST_TMP/fake-play-seconds"
sleep 0.4

act back
wait_for 5 files_ready "$V"
assert_eq "Movies" "$(q .files.selected)" "Back → parent with Movies selected"

# Files without a program are listed but not opened.
act down down
assert_eq "cover.jpg:image:false" "$(q '.files.selected + ":" + .files.type + ":" + (.files.openable|tostring)')" \
    "image type without a program: not openable"
act accept
assert_eq "idle:files" "$($QS_CMD ipc call app status):$(q .view)" "Enter on it does nothing"
act down down
assert_eq "notes.txt::false" "$(q '.files.selected + ":" + .files.type + ":" + (.files.openable|tostring)')" \
    "unknown type: not openable"
act accept
assert_eq "idle" "$($QS_CMD ipc call app status)" "Enter on an unknown file does nothing"
shot 07-files-other-types

down_to Series
act accept
wait_for 5 files_ready "$V/Series"
act accept
wait_for 5 files_ready "$V/Series/Season 1"
assert_eq "..|e01.mkv|e02.mkv|e2.mkv|e10.mkv" "$(names)" "natural sort (e2 before e10)"
act up accept
wait_for 5 files_ready "$V/Series"
assert_eq "Season 1" "$(q .files.selected)" ".. goes to the parent, folder we came from selected"
act back
wait_for 5 files_ready "$V"
assert_eq "Series" "$(q .files.selected)" "back at the start dir, Series remembered"

down_to Empty
act accept
wait_for 5 files_ready "$V/Empty"
assert_eq "1" "$(q .files.count)" "empty dir shows only .."
shot 07-files-empty

# Above the start directory: the whole file system.
act back back
wait_for 5 files_ready "$LOUNGE_TEST_TMP"
assert_eq "videos" "$(q .files.selected)" "Back above the start dir goes to its parent"
down_to media
act accept
wait_for 5 files_ready "$LOUNGE_TEST_TMP/media"
act accept
wait_for 5 files_ready "$LOUNGE_TEST_TMP/media/USB Stick"
assert_eq "clips" "$(q .files.selected)" "USB mount opens"
if [ -d /root ] && ! [ -r /root ]; then
    for ((k = 0; k < 20; k++)); do [ "$(q .files.dir)" = "/" ] && break; act back; sleep 0.2; done
    wait_for 5 files_ready "/"
    down_to root
    act accept
    wait_for 5 files_ready "/root"
    assert_match "No permission" "$(q .files.hint)" "unreadable folder shows a hint"
fi
for ((k = 0; k < 20; k++)); do [ "$(q .files.dir)" = "/" ] && break; act back; sleep 0.2; done
assert_eq "/" "$(q .files.dir)" "Back walks up to /"
shot 08-files-fsroot
assert_eq "false" "$(q '.files.names | index("..") != null')" "no .. row at /"
act back
assert_eq "menu" "$(q .view)" "Back at / returns to the menu"
act accept
wait_for 5 files_ready "/"
assert_eq "files:/" "$(q '.view + ":" + .files.dir')" "reopening Files keeps the folder"
$QS_CMD ipc call app home >/dev/null
sleep 0.2
assert_eq "menu" "$(q .view)" "Home (no app) returns to the menu from the browser"

# ---------------------------------------------------------------------------
section "settings"
act up left accept
assert_eq "settings" "$(q .view)" "Settings opens"
shot 09-settings

# Wi-Fi (fake NetworkManager, see run-headless.sh).
wifi() { q ".settings.wifi.$1"; }
wifi_rows() { q '.settings.wifi.rows | join("|")'; }
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.summary)\" = Home ]"
assert_eq "Home" "$(wifi summary)" "Settings shows the connected network"
act accept
assert_eq "wifi" "$(q .settings.picker)" "Wi-Fi panel opens"
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r '.settings.wifi.rows | length')\" = 4 ]"
assert_eq "<radio>|Home|Café|Neighbour" "$(wifi_rows)" "on/off row, then networks (connected first, then by signal)"
shot 10-wifi
act down down down accept
assert_eq "password" "$(wifi dialog)" "new secured network asks for the password"
assert_eq "ok" "$($QS_CMD ipc call dev type wrong)" "typing into the password field"
shot 10-wifi-password
act accept
wait_for 5 bash -c "$QS_CMD ipc call dev state | jq -r .settings.wifi.lastResult | grep -q ^error"
assert_match "Secrets were required" "$(wifi lastResult)" "wrong password: error"
assert_match "Wi-Fi: " "$(q .toast)" "error shown as a toast"
act accept
$QS_CMD ipc call dev type secret >/dev/null
act accept
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.status.ssid)\" = Neighbour ]"
assert_eq "Neighbour" "$(wifi status.ssid)" "right password connects"
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.rows[1])\" = Neighbour ]"
assert_eq "Neighbour" "$(wifi selected)" "selection follows the network to the top"
act accept
assert_eq "forget" "$(wifi dialog)" "Enter on the connected network offers Forget"
assert_eq "0" "$(wifi dialogButton)" "Cancel is the default"
act right accept
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.lastResult)\" = ok:forget:Neighbour ]"
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.summary)\" = 'Not connected' ]"
assert_eq "Not connected" "$(wifi summary)" "forgotten: disconnected"
down_to_wifi() { local c; c=$(wifi index); while [ "$c" -gt 0 ]; do act up; c=$((c - 1)); done; for ((k = 0; k < $1; k++)); do act down; done; }
down_to_wifi 1
assert_eq "Home" "$(wifi selected)" "Home (saved) selected"
act accept
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.status.ssid)\" = Home ]"
assert_eq "Home" "$(wifi status.ssid)" "saved network connects without a password"
act pageUp accept
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.status.radio)\" = false ]"
assert_eq "<radio>" "$(wifi_rows)" "Wi-Fi off: no networks listed"
act accept
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r .settings.wifi.status.radio)\" = true ]"
assert_eq "true" "$(wifi status.radio)" "Wi-Fi back on"
act back
assert_eq ":wifi" "$(q '.settings.picker + ":" + .settings.selected')" "Back closes the panel"

# Sound (fake PipeWire, see run-headless.sh).
act down
assert_eq "sound" "$(q .settings.selected)" "Sound row under Wi-Fi"
act accept
wait_for 5 bash -c "$QS_CMD ipc call dev state | jq -r '.settings.pickerLabels | join(\"|\")' | grep -q 'HDMI 2'"
assert_eq "♪  Play test sound|✓  HDMI 1 (LG TV)|     HDMI 2" "$(q '.settings.pickerLabels | join("|")')" \
    "test sound, then outputs with the default checked"
shot 11-sound
act accept
wait_for 5 test -s "$FAKE_PW/played"
assert_match "Front_Center.wav" "$(cat "$FAKE_PW/played")" "Play test sound plays it"
act accept
wait_for 5 bash -c "$QS_CMD ipc call dev state | jq -r '.settings.pickerLabels[2]' | grep -q 'HDMI 2'"
act down down accept
sleep 0.5
assert_eq "hdmi1" "$(jq -r '.[0].metadata[0].value.name' "$FAKE_PW/dump.json")" "choosing an output makes it the default"
wait_for 5 bash -c "[ \"\$($QS_CMD ipc call dev state | jq -r '.settings.index')\" = 1 ]"

act down down down down down accept
assert_eq "accent" "$(q .settings.picker)" "accent picker opens"
act down accept
sleep 0.5
assert_eq "#4dd0a1" "$(q .accent)" "accent changes live"
assert_eq "#4dd0a1" "$(jq -r .theme.accent "$LOUNGE_SETTINGS")" "accent saved to settings.json"
assert_eq "$V" "$(jq -r .files.startDir "$LOUNGE_SETTINGS")" "other settings preserved"
act down accept down accept
sleep 0.5
assert_eq "1.2" "$(q .fontScale)" "font size Large applies"
shot 12-settings-large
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
shot 13-confirm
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
shot 14-pick
act down down down accept
sleep 0.5
assert_eq "Movies" "$(q .settings.dirPicker.dir | xargs basename)" "entered Movies in pick mode"
assert_eq "[ Use this folder ]" "$(q .settings.dirPicker.selected)" "pick row selected in Movies"
act accept
sleep 0.4
assert_eq "$V/Movies" "$(jq -r .files.startDir "$LOUNGE_SETTINGS")" "start dir saved"
assert_eq "" "$(q .settings.picker)" "picker closed"

act down down down down down down accept
assert_eq "about" "$(q .settings.picker)" "About opens"
sleep 0.5
shot 15-about
act back up
assert_eq "console" "$(q .settings.selected)" "Console row"
act accept
assert_eq "running:terminal" "$($QS_CMD ipc call app status)" "Console starts the terminal"
assert_true "{appScale*15} expanded to 30 (ui.appScale 2)" pgrep -f "^sleep 30\$"
$QS_CMD ipc call app home >/dev/null
sleep 0.3
assert_eq "hidden:terminal" "$(status)" "Home hides it"
assert_eq "settings" "$(q .view)" "back in Settings"
act accept
assert_eq "running:terminal" "$(status)" "Console again brings the same one back"
assert_eq "1" "$(pgrep -cf '^sleep 30$')" "no second console started"
stop_app
sleep 0.4

# Tiles from installed applications (fixture .desktop files).
labels() { q '.settings.pickerLabels | join("|")'; }
act up accept
assert_eq "tiles" "$(q .settings.picker)" "Tiles picker opens"
wait_for 5 bash -c "$QS_CMD ipc call dev state | jq -r '.settings.pickerLabels | join(\"|\")' | grep -q Sleeper"
assert_eq "+  Jellyfin|+  Sleeper" "$(labels)" "installed apps listed, web apps first"
shot 16-tiles
act down accept
sleep 0.5
assert_eq "Sleeper" "$(jq -r '.tiles[0].label' "$LOUNGE_SETTINGS")" "tile saved to settings.json"
assert_eq '["sleep","30"]' "$(jq -c '.tiles[0].cmd' "$LOUNGE_SETTINGS")" "with the command from Exec"
act accept
assert_match "^✕  Remove Sleeper\|\+  Jellyfin$" "$(labels)" "added tile offered for removal, not for adding"
act back back
assert_eq "menu" "$(q .view)" "back on the menu"
assert_match "Sleeper" "$(q '.menu.labels | join("|")')" "new tile on the main menu"
act down
t=$(q '.menu.labels | index("Sleeper")')
for ((k = 0; k < 10; k++)); do [ "$(q .menu.index)" -lt "$t" ] || break; act right; done
assert_eq "tile:sleeper" "$(q .menu.selected)" "tile selected"
act accept
assert_eq "running:tile:sleeper" "$(status)" "the tile starts its program"
pid1=$(cat "$LOUNGE_RUNTIME_DIR/lounge.pid")

section "app in the background"
$QS_CMD ipc call app home >/dev/null
sleep 0.3
assert_eq "hidden:tile:sleeper" "$(status)" "Home hides the app"
assert_eq "menu:tile:sleeper" "$(q '.view + ":" + .menu.background')" "menu knows the background app"
sleep 0.4
shot 17-menu-tile
act accept
assert_eq "running:tile:sleeper" "$(status)" "its tile brings it back"
assert_eq "$pid1" "$(cat "$LOUNGE_RUNTIME_DIR/lounge.pid")" "same process, not restarted"
$QS_CMD ipc call app home >/dev/null
sleep 0.3
act down
assert_eq "running:return" "$(q '.menu.zone + ":" + .menu.selected')" "Down → running app panel, Return"
sleep 0.4
shot 18-running-panel
act accept
assert_eq "running:tile:sleeper" "$(status)" "Return brings it back"
assert_eq "tiles" "$(q .menu.zone)" "panel closed"
$QS_CMD ipc call app home >/dev/null
sleep 0.3
assert_eq "true" "$($QS_CMD ipc call app launch fake 30)" "another app while one is hidden"
assert_eq "Closing Sleeper…" "$(q .toast)" "the hidden one is closed first"
wait_for 6 bash -c "[ \"\$($QS_CMD ipc call app status)\" = running:fake ]"
assert_eq "running:fake" "$(status)" "then the new one starts"
$QS_CMD ipc call app home >/dev/null
sleep 0.3
act down right
assert_eq "close" "$(q .menu.selected)" "Right → Close"
act accept
wait_for 6 is_idle
assert_eq "idle" "$(status)" "Close ends the app"
sleep 0.3
assert_eq "tiles" "$(q .menu.zone)" "panel gone with the app"
act back up
act up left accept
act pageDown up up accept
assert_eq "tiles" "$(q .settings.picker)" "Tiles picker again"
act accept
sleep 0.5
assert_eq "[]" "$(jq -c '.tiles' "$LOUNGE_SETTINGS")" "Remove deletes the tile"
act back
assert_eq "menu" "$(q .view)" "Back leaves settings"
assert_eq "false" "$(q '.menu.labels | any(. == "Sleeper")')" "tile gone from the menu"

# ---------------------------------------------------------------------------
section "hot reload adoption"
assert_eq "true" "$($QS_CMD ipc call app launch fake 30)" "launch fake 30"
# Quickshell reloads only when the content changes (it compares hashes).
echo "// reload $(date +%s%N)" >>"$LOUNGE_TEST_TMP/shell/MainMenu.qml"
sleep 2.5
assert_eq "running:fake" "$($QS_CMD ipc call app status)" "after hot reload the running app is adopted"
assert_eq "running:fake" "$(lounge-status)" "the app survived the reload"
stop_app
assert_eq "idle" "$(status)" "the adopted app can be closed"

section "start failure"
cp "$LOUNGE_SETTINGS" "$LOUNGE_TEST_TMP/settings.bak"
jq '.apps[0].cmd = ["/nonexistent/browser"]' "$LOUNGE_TEST_TMP/settings.bak" >"$LOUNGE_SETTINGS"
sleep 1.5
act up down left left accept
sleep 0.8
assert_match "Could not start Browser" "$(q .toast)" "failed start shows a toast"
assert_eq "idle" "$($QS_CMD ipc call app status)" "state stays idle"
cp "$LOUNGE_TEST_TMP/settings.bak" "$LOUNGE_SETTINGS"

echo "  screenshots: $SHOTS"
summary
