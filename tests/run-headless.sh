#!/usr/bin/env bash
# run-headless.sh <test-script> [args...]
#
# Starts an isolated, offscreen Lounge Shell instance in dev mode (its own copy
# of shell/, settings, runtime dir and a fixture media tree), runs the test
# against it and fails if the launcher logged QML errors.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

command -v quickshell >/dev/null || { echo "quickshell not installed — skipping $1"; exit 0; }
command -v jq >/dev/null || { echo "jq is required"; exit 1; }

TMP="$(mktemp -d)"
export LOUNGE_TEST_TMP="$TMP"
export LOUNGE_DEV=1
export LOUNGE_RUNTIME_DIR="$TMP/run"
export LOUNGE_SETTINGS="$TMP/config/settings.json"
export LOUNGE_LOG="$TMP/app.log"
export PATH="$ROOT/deploy/pi/bin:$PATH"
export QT_QPA_PLATFORM=offscreen
mkdir -p "$LOUNGE_RUNTIME_DIR" "$TMP/config"

# A private copy gives the instance a unique IPC identity (a `make local`
# window running at the same time does not interfere).
cp -r "$ROOT/shell" "$TMP/shell"
export QS_CMD="quickshell -p $TMP/shell"

# Fixture media tree.
V="$TMP/videos"
mkdir -p "$V/Movies" "$V/Series/Season 1" "$V/Empty" "$V/.hidden-dir" "$TMP/media/USB Stick/clips"
touch "$V/Movies/alpha.mkv" "$V/Movies/Beta.MP4" "$V/Movies/zażółć gęślą.mkv" \
      "$V/Series/Season 1/e01.mkv" "$V/Series/Season 1/e02.mkv" \
      "$V/Series/Season 1/e2.mkv" "$V/Series/Season 1/e10.mkv" "$V/cover.jpg" \
      "$V/notes.txt" "$V/.secret.mkv" "$V/intro.webm" "$TMP/media/USB Stick/clips/c.avi"

# Fake NetworkManager: Home (connected, saved), an open café, a secured
# neighbour network (password "secret").
export LOUNGE_NMCLI="$ROOT/tests/fake-nmcli" FAKE_NM="$TMP/nm"
mkdir -p "$FAKE_NM"
echo enabled >"$FAKE_NM/radio"
echo secret >"$FAKE_NM/password"
printf 'Home\t80\tWPA2\nCafé\t60\t\nNeighbour\t40\tWPA2\n' >"$FAKE_NM/networks"
echo Home >"$FAKE_NM/active"
printf 'u-home\tHome\n' >"$FAKE_NM/saved"

# Fake playerctl: records the pause on Home.
export LOUNGE_PLAYERCTL="$TMP/fake-playerctl" FAKE_PLAYERCTL_LOG="$TMP/playerctl.log"
printf '#!/bin/sh\necho "$@" >>"%s"\n' "$FAKE_PLAYERCTL_LOG" >"$LOUNGE_PLAYERCTL"
chmod +x "$LOUNGE_PLAYERCTL"

# Fake PipeWire: two HDMI outputs, the first one is the default.
export FAKE_PW="$TMP/pw" LOUNGE_PW_DUMP="$ROOT/tests/fake-pw-dump" \
       LOUNGE_WPCTL="$ROOT/tests/fake-wpctl" LOUNGE_PW_PLAY="$ROOT/tests/fake-pw-play"
mkdir -p "$FAKE_PW"
export LOUNGE_TEST_SOUND="$FAKE_PW/Front_Center.wav"
: >"$LOUNGE_TEST_SOUND"
cat >"$FAKE_PW/dump.json" <<'JSON'
[{"id": 30, "type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"},
  "metadata": [{"key": "default.audio.sink", "value": {"name": "hdmi0"}}]},
 {"id": 51, "type": "PipeWire:Interface:Node",
  "info": {"props": {"media.class": "Audio/Sink", "node.name": "hdmi0", "node.description": "HDMI 1 (LG TV)"}}},
 {"id": 52, "type": "PipeWire:Interface:Node",
  "info": {"props": {"media.class": "Audio/Sink", "node.name": "hdmi1", "node.description": "HDMI 2"}}}]
JSON

# Installed applications for Settings → Tiles: a Chromium web app and a
# program that can really run.
export LOUNGE_APPS_DIRS="$TMP/appdata"
mkdir -p "$LOUNGE_APPS_DIRS/applications"
printf '[Desktop Entry]\nType=Application\nName=Jellyfin\nExec=chromium --app-id=abc %%U\n' \
    >"$LOUNGE_APPS_DIRS/applications/chrome-abc-Default.desktop"
printf '[Desktop Entry]\nType=Application\nName=Sleeper\nExec=sleep 30\n' \
    >"$LOUNGE_APPS_DIRS/applications/sleeper.desktop"

# Fixture settings: fake player (videos), images without a program, fixture
# paths, short display confirmation.
cat >"$LOUNGE_SETTINGS" <<EOF
{
  "files": {
    "startDir": "$V",
    "mountRoots": ["$TMP/media"],
    "types": [
      { "id": "video", "label": "Video", "icon": "film", "extensions": ["mkv", "mp4", "webm", "avi"],
        "open": ["sh", "-c", "sleep \$(cat $TMP/fake-play-seconds 2>/dev/null || echo 2)", "fake-player"] },
      { "id": "image", "label": "Image", "icon": "image", "extensions": ["jpg"] }
    ]
  },
  "display": { "confirmSeconds": 3 },
  "terminal": { "label": "Console", "cmd": ["sleep", "{appScale*15}"] },
  "apps": [
    { "id": "browser", "label": "Browser", "icon": "globe", "cmd": ["sleep", "60"], "useStartUrl": true },
    { "id": "files", "label": "Files", "icon": "folder", "view": "files" }
  ]
}
EOF

quickshell -p "$TMP/shell" >"$TMP/qs.log" 2>&1 &
QS_PID=$!

cleanup() {
    kill "$QS_PID" 2>/dev/null
    wait "$QS_PID" 2>/dev/null
    lounge-stop 1 >/dev/null 2>&1
    if [ -n "${KEEP_TMP:-}" ]; then echo "kept $TMP"; else rm -rf "$TMP"; fi
}
trap cleanup EXIT

ready() { $QS_CMD ipc call app status >/dev/null 2>&1; }
if ! wait_for 15 ready; then
    echo "launcher did not start:"; cat "$TMP/qs.log"; exit 1
fi

"$ROOT/$1" "${@:2}"
rc=$?

# QML runtime errors/warnings from our files fail the run.
errors=$(grep -E "ERROR|TypeError|ReferenceError|qml:.*(Unable|Cannot|is not)|\.qml:[0-9]+" "$TMP/qs.log" \
         | grep -v "built against Qt" || true)
if [ -n "$errors" ]; then
    echo; echo "${C_FAIL}launcher log contains errors:${C_OFF}"; echo "$errors"
    rc=1
fi
exit "$rc"
