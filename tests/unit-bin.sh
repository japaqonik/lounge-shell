#!/usr/bin/env bash
# Unit tests for deploy/pi/bin helper scripts. Runs locally, no GUI needed.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

TMP="$(mktemp -d)"
export LOUNGE_RUNTIME_DIR="$TMP/run"
export LOUNGE_SETTINGS="$TMP/settings.json"
FAKEBIN="$TMP/fakebin"
mkdir -p "$LOUNGE_RUNTIME_DIR" "$FAKEBIN"
export PATH="$ROOT/deploy/pi/bin:$PATH"

cleanup() {
    lounge-stop 1 >/dev/null 2>&1
    rm -rf "$TMP"
}
trap cleanup EXIT

PIDF="$LOUNGE_RUNTIME_DIR/lounge.pid"
is_idle() { [ "$(lounge-status)" = "idle" ]; }

# ---------------------------------------------------------------------------
section "lounge-status / lounge-stop when idle"
assert_eq "idle" "$(lounge-status)" "status is idle without PID file"
assert_eq "idle" "$(lounge-stop)" "stop prints idle without PID file"
echo "999999 999999 ghost" >"$PIDF"
assert_eq "idle" "$(lounge-status)" "status is idle with a stale PID file"
assert_true "stale PID file removed" test ! -e "$PIDF"

# ---------------------------------------------------------------------------
section "lounge-run usage"
lounge-run >/dev/null 2>&1; assert_eq 2 $? "no args → exit 2"
lounge-run onlyid >/dev/null 2>&1; assert_eq 2 $? "id without command → exit 2"

# ---------------------------------------------------------------------------
section "lounge-run foreground: exit code and PID file"
lounge-run t1 sh -c 'exit 7'; assert_eq 7 $? "returns the app exit code"
assert_true "PID file removed after exit" test ! -e "$PIDF"
lounge-run t1 /nonexistent/binary 2>/dev/null; assert_eq 127 $? "missing command → 127"

lounge-run fg sleep 5 &
fgpid=$!
wait_for 2 test -s "$PIDF"
read -r w a i <"$PIDF"
assert_eq "$fgpid" "$w" "PID file holds the wrapper pid"
assert_eq "fg" "$i" "PID file holds the app id"
assert_true "app pid alive" kill -0 "$a"
assert_eq "running:fg" "$(lounge-status)" "status reports running:fg"

lounge-run second sleep 1; assert_eq 99 $? "second instance → exit 99"
lounge-run --detach second sleep 1; assert_eq 99 $? "second detached instance → exit 99"

kill -TERM "$fgpid"
wait "$fgpid"; rc=$?
assert_eq 143 "$rc" "SIGTERM is forwarded to the app (exit 143)"
assert_true "app process gone" bash -c "! kill -0 $a 2>/dev/null"
assert_true "idle after TERM" is_idle

# ---------------------------------------------------------------------------
section "lounge-run --detach + lounge-wait + lounge-stop"
start=$(date +%s.%N)
lounge-run --detach det sleep 30; rc=$?
assert_eq 0 "$rc" "detach returns 0 when started"
assert_eq "running:det" "$(lounge-status)" "status running:det"
read -r w a i <"$PIDF"
pgid=$(ps -o pgid= -p "$w" | tr -d ' ')
assert_eq "$w" "$pgid" "detached wrapper leads its own process group"

( lounge-wait; echo done >"$TMP/waited" ) &
waiter=$!
sleep 0.3
assert_true "lounge-wait blocks while app runs" test ! -e "$TMP/waited"
out=$(lounge-stop)
assert_eq "stopped:det" "$out" "lounge-stop stops gracefully"
wait_for 2 test -e "$TMP/waited"
assert_true "lounge-wait returns after stop" test -e "$TMP/waited"
wait "$waiter" 2>/dev/null
assert_true "idle after stop" is_idle
el=$(awk -v s="$start" -v e="$(date +%s.%N)" 'BEGIN { print (e - s < 5) ? "fast" : "slow" }')
assert_eq "fast" "$el" "detach/stop cycle is fast"

lounge-run --detach quick true; rc=$?
assert_eq 0 "$rc" "detach of an instantly finishing app → 0"
wait_for 2 is_idle
assert_true "idle after instant app" is_idle
lounge-run --detach bad /nonexistent/binary; rc=$?
assert_eq 127 "$rc" "detach of a missing command → 127"
assert_true "idle after failed start" is_idle

assert_true "lounge-wait returns at once when idle" timeout 2 lounge-wait

# ---------------------------------------------------------------------------
section "lounge-stop escalation (app ignores SIGTERM)"
cat >"$FAKEBIN/stubborn" <<'EOF'
#!/usr/bin/env bash
trap '' TERM
sleep 30 &
wait $!
EOF
chmod +x "$FAKEBIN/stubborn"
lounge-run --detach stub "$FAKEBIN/stubborn"
read -r w a i <"$PIDF"
out=$(lounge-stop 0.5)
assert_eq "killed:stub" "$out" "stop escalates to SIGKILL"
assert_true "app killed" bash -c "! kill -0 $a 2>/dev/null"
assert_true "idle after kill" is_idle
lounge-run --detach after sleep 1; rc=$?
assert_eq 0 "$rc" "lock is free again after kill"
lounge-stop >/dev/null

# ---------------------------------------------------------------------------
section "lounge-run handles arguments with spaces and unicode"
lounge-run args sh -c 'printf "%s|" "$@" >"$0"' "$TMP/args.out" "a b" "zażółć gęślą.mkv"
assert_eq "a b|zażółć gęślą.mkv|" "$(cat "$TMP/args.out")" "argv passed unchanged"

# ---------------------------------------------------------------------------
section "lounge-apply-display"
cat >"$FAKEBIN/wlr-randr" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "--json" ]; then
    [ "${FAKE_WLR_FORMAT:-json}" = json ] || exit 1
    cat <<'J'
[{"name":"HDMI-A-2","enabled":false,"modes":[{"width":1280,"height":720,"refresh":60.0}]},
 {"name":"HDMI-A-1","enabled":true,"scale":2.0,"modes":[
   {"width":3840,"height":2160,"refresh":60.0,"preferred":true,"current":false},
   {"width":3840,"height":2160,"refresh":29.97,"preferred":false,"current":true},
   {"width":3840,"height":2160,"refresh":30.0,"preferred":false,"current":false},
   {"width":1920,"height":1080,"refresh":60.0,"preferred":false,"current":false},
   {"width":1920,"height":1080,"refresh":59.94,"preferred":false,"current":false}]}]
J
    exit 0
fi
if [ $# -eq 0 ]; then
    cat <<'T'
HDMI-A-2 "Disabled output"
  Enabled: no
  Modes:
    1280x720 px, 60.000000 Hz
HDMI-A-1 "Samsung Electric Company SAMSUNG (HDMI-A-1)"
  Make: Samsung Electric Company
  Enabled: yes
  Modes:
    3840x2160 px, 60.000000 Hz (preferred)
    3840x2160 px, 29.970000 Hz (current)
    3840x2160 px, 30.000000 Hz
    1920x1080 px, 60.000000 Hz
  Position: 0,0
  Transform: normal
  Scale: 2.000000
T
    exit 0
fi
echo "$*" >>"$FAKE_WLR_LOG"
EOF
chmod +x "$FAKEBIN/wlr-randr"
export FAKE_WLR_LOG="$TMP/wlr.log"
PATH="$FAKEBIN:$PATH"

for fmt in json text; do
    export FAKE_WLR_FORMAT=$fmt
    list=$(lounge-apply-display --list | tr '\n' ' ')
    assert_eq "3840x2160@60 3840x2160@30 1920x1080@60 " "$list" "--list ($fmt): sorted, rounded, de-duplicated, enabled output only"

    : >"$FAKE_WLR_LOG"
    rm -f "$LOUNGE_SETTINGS"
    lounge-apply-display >/dev/null
    assert_match "^--output HDMI-A-1 --mode 3840x2160@30(\.0+)?Hz --scale 2$" "$(cat "$FAKE_WLR_LOG")" "defaults ($fmt): 4K@30 (not 29.97), scale 2"

    : >"$FAKE_WLR_LOG"
    echo '{"display":{"mode":"1920x1080@60","scale":1.5}}' >"$LOUNGE_SETTINGS"
    lounge-apply-display >/dev/null
    assert_match "^--output HDMI-A-1 --mode 1920x1080@60(\.0+)?Hz --scale 1.5$" "$(cat "$FAKE_WLR_LOG")" "settings.json ($fmt)"

    : >"$FAKE_WLR_LOG"
    lounge-apply-display 3840x2160@60Hz 2 >/dev/null
    assert_match "^--output HDMI-A-1 --mode 3840x2160@60(\.0+)?Hz --scale 2$" "$(cat "$FAKE_WLR_LOG")" "explicit args with Hz suffix ($fmt)"
done

: >"$FAKE_WLR_LOG"
lounge-apply-display 3840x2160@59 2 >/dev/null
assert_match "@60(\.0+)?Hz" "$(cat "$FAKE_WLR_LOG")" "closest refresh rate is chosen"
lounge-apply-display 1024x768@60 1 >/dev/null 2>&1; assert_eq 3 $? "unknown resolution → exit 3"
lounge-apply-display bogus 1 >/dev/null 2>&1; assert_eq 2 $? "invalid mode → exit 2"
NOFAKE="${PATH#"$FAKEBIN:"}"
PATH="$NOFAKE" lounge-apply-display --list >/dev/null 2>&1
rc=$?
if PATH="$NOFAKE" command -v wlr-randr >/dev/null 2>&1; then pass "real wlr-randr present (skip missing check)"; else assert_eq 2 "$rc" "missing wlr-randr → exit 2"; fi

# ---------------------------------------------------------------------------
section "lounge-chromium"
CHR="$TMP/chromium-profile"
mkdir -p "$CHR/Default"
printf '%s' '{"profile":{"exit_type":"Crashed","exited_cleanly":false,"name":"x"}}' >"$CHR/Default/Preferences"
cat >"$FAKEBIN/fake-chromium" <<'SH'
#!/bin/sh
printf '%s\n' "$@"
SH
chmod +x "$FAKEBIN/fake-chromium"
out=$(LOUNGE_CHROMIUM="$FAKEBIN/fake-chromium" lounge-chromium --kiosk "--user-data-dir=$CHR" "https://a b")
assert_eq "--kiosk|--user-data-dir=$CHR|https://a b" "$(tr '\n' '|' <<<"$out" | sed 's/|$//')" "passes all arguments through"
assert_eq '{"profile":{"exit_type":"Normal","exited_cleanly":true,"name":"x"}}' "$(cat "$CHR/Default/Preferences")" "marks the last exit as clean"
LOUNGE_CHROMIUM="$FAKEBIN/fake-chromium" HOME="$TMP/nohome" lounge-chromium x >/dev/null; assert_eq 0 $? "works without a profile"

section "lounge-info"
info=$(lounge-info)
assert_match "hostname=." "$info" "prints hostname"
assert_match "ip=" "$info" "prints ip"
assert_match "quickshell=" "$info" "prints quickshell version"

section "lounge-wifi"
export FAKE_NM="$TMP/nm"
mkdir -p "$FAKE_NM"
echo enabled >"$FAKE_NM/radio"
echo secret >"$FAKE_NM/password"
printf 'Home\t80\tWPA2\nCafé: free\t60\t\nNeighbour\t40\tWPA2\nHome\t30\tWPA2\n' >"$FAKE_NM/networks"
printf 'Home\n' >"$FAKE_NM/active"
printf 'u-home\tHome\n' >"$FAKE_NM/saved"
W() { LOUNGE_NMCLI="$ROOT/tests/fake-nmcli" lounge-wifi "$@"; }
assert_eq '{"available":true,"radio":true,"device":"wlan0","ssid":"Home","signal":80,"ip":"10.0.0.7"}' "$(W status)" "status JSON"
assert_eq 'Home:80:true:true:true|Café: free:60:false:false:false|Neighbour:40:true:false:false' \
    "$(W list | jq -r 'map("\(.ssid):\(.signal):\(.secure):\(.inUse):\(.saved)") | join("|")')" \
    "list: in use first, then by signal; one entry per SSID; ':' in names; open/saved flags"
W connect "Café: free"; assert_eq 0 $? "connect to an open network"
assert_eq "Café: free" "$(W status | jq -r .ssid)" "now connected to it"
assert_eq "true" "$(W list | jq -r '.[] | select(.ssid == "Café: free") | .saved')" "open network is saved after connecting"
W connect Home; assert_eq 0 $? "connect to a saved network (con up)"
assert_eq "Home" "$(W status | jq -r .ssid)" "back on Home"
err=$(echo wrong | W connect Neighbour --password-stdin 2>&1); rc=$?
assert_eq 1 "$rc" "wrong password → exit 1"
assert_match "Secrets were required" "$err" "nmcli error message on stderr, without 'Error:'"
echo secret | W connect Neighbour --password-stdin; assert_eq 0 $? "right password connects"
assert_eq "Neighbour" "$(W status | jq -r .ssid)" "connected to Neighbour"
W forget Neighbour; assert_eq 0 $? "forget a saved network"
assert_eq "false" "$(W list | jq -r '.[] | select(.ssid == "Neighbour") | .saved')" "no longer saved"
W forget Nope 2>/dev/null; assert_eq 1 $? "forget an unknown network → exit 1"
W radio off; assert_eq "false:" "$(W status | jq -r '"\(.radio):\(.ssid)"')" "radio off: disconnected"
assert_eq "[]" "$(W list)" "radio off: no networks"
W radio on; assert_eq "true" "$(W status | jq -r .radio)" "radio on"
W bogus 2>/dev/null; assert_eq 2 $? "unknown command → exit 2"
assert_eq '{"available":false}' "$(LOUNGE_NMCLI=/nonexistent lounge-wifi status)" "no NetworkManager → available:false"
LOUNGE_NMCLI=/nonexistent lounge-wifi list 2>/dev/null; assert_eq 3 $? "no NetworkManager → exit 3"

section "lounge-apps"
AD="$TMP/apps"
mkdir -p "$AD/user/applications" "$AD/user/icons/hicolor/128x128/apps" "$AD/sys/applications/sub" "$AD/sys/pixmaps"
cat >"$AD/user/applications/chrome-abc123-Default.desktop" <<'DESK'
[Desktop Entry]
Version=1.0
Type=Application
Name=Jellyfin
Name[pl]=Jellyfin PL
Exec=/usr/bin/chromium --user-data-dir=/home/x/.config/lounge/chromium --profile-directory=Default --app-id=abc123 %U
Icon=chrome-abc123-Default
DESK
: >"$AD/user/icons/hicolor/128x128/apps/chrome-abc123-Default.png"
cat >"$AD/sys/applications/sub/my-app.desktop" <<'DESK'
[Desktop Entry]
Type=Application
Name=My App
Exec="/opt/my app/run" --flag %F
Icon=myapp
[Desktop Action Other]
Name=Ignored
Exec=other
DESK
: >"$AD/sys/pixmaps/myapp.png"
printf '[Desktop Entry]\nType=Application\nName=Hidden\nExec=x\nNoDisplay=true\n' >"$AD/sys/applications/hidden.desktop"
printf '[Desktop Entry]\nType=Application\nName=Top\nExec=htop\nTerminal=true\n' >"$AD/sys/applications/htop.desktop"
printf '[Desktop Entry]\nType=Application\nName=System copy\nExec=old\n' >"$AD/sys/applications/chrome-abc123-Default.desktop"
apps=$(LOUNGE_APPS_DIRS="$AD/user:$AD/sys" lounge-apps list)
assert_eq "chrome-abc123-Default|sub-my-app" "$(jq -r 'map(.id) | join("|")' <<<"$apps")" \
    "PWAs first; NoDisplay, Terminal and overridden system entries skipped; subdir ids"
assert_eq "Jellyfin:true" "$(jq -r '.[0] | "\(.name):\(.pwa)"' <<<"$apps")" "unlocalised name, PWA detected"
assert_eq "lounge-chromium" "$(jq -r '.[0].cmd[0]' <<<"$apps")" "PWA runs through lounge-chromium"
assert_match "--force-device-scale-factor=\{uiScale\}.*--app-id=abc123" "$(jq -r '.[0].cmd | join(" ")' <<<"$apps")" \
    "browser options plus the original arguments"
assert_eq "false" "$(jq -r '.[0].cmd | any(. == "%U")' <<<"$apps")" "field codes removed"
assert_eq "$AD/user/icons/hicolor/128x128/apps/chrome-abc123-Default.png" "$(jq -r '.[0].icon' <<<"$apps")" "theme icon found"
assert_eq '["/opt/my app/run","--flag"]' "$(jq -c '.[1].cmd' <<<"$apps")" "quoted Exec split, %F dropped"
assert_eq "$AD/sys/pixmaps/myapp.png" "$(jq -r '.[1].icon' <<<"$apps")" "pixmaps icon found"
lounge-apps bogus 2>/dev/null; assert_eq 2 $? "usage → exit 2"

section "lounge-sound"
SD="$TMP/sound"
mkdir -p "$SD"
cat >"$SD/dump.json" <<'JSON'
[
 {"id": 30, "type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"},
  "metadata": [{"subject": 0, "key": "default.audio.sink", "type": "Spa:String:JSON",
                "value": {"name": "alsa_output.hdmi0"}}]},
 {"id": 51, "type": "PipeWire:Interface:Node",
  "info": {"props": {"media.class": "Audio/Sink", "node.name": "alsa_output.hdmi0",
                     "node.description": "Built-in Audio Digital Stereo (HDMI)"}}},
 {"id": 52, "type": "PipeWire:Interface:Node",
  "info": {"props": {"media.class": "Audio/Sink", "node.name": "alsa_output.hdmi1"}}},
 {"id": 60, "type": "PipeWire:Interface:Node",
  "info": {"props": {"media.class": "Stream/Output/Audio", "node.name": "chromium"}}}
]
JSON
printf '#!/bin/sh\ncat "%s/dump.json"\n' "$SD" >"$FAKEBIN/fake-pw-dump"
printf '#!/bin/sh\necho "$@" >"%s/wpctl.log"\n' "$SD" >"$FAKEBIN/fake-wpctl"
printf '#!/bin/sh\necho "$@" >"%s/play.log"\n' "$SD" >"$FAKEBIN/fake-pw-play"
chmod +x "$FAKEBIN"/fake-pw-dump "$FAKEBIN"/fake-wpctl "$FAKEBIN"/fake-pw-play
S() { LOUNGE_PW_DUMP="$FAKEBIN/fake-pw-dump" LOUNGE_WPCTL="$FAKEBIN/fake-wpctl" LOUNGE_PW_PLAY="$FAKEBIN/fake-pw-play" lounge-sound "$@"; }
st=$(S status)
assert_eq "true:51:Built-in Audio Digital Stereo (HDMI)" "$(jq -r '"\(.available):\(.default.id):\(.default.description)"' <<<"$st")" "default output from the metadata"
assert_eq "51:true|52:false" "$(jq -r '.outputs | map("\(.id):\(.default)") | join("|")' <<<"$st")" "only sinks are outputs (no streams)"
assert_eq "alsa_output.hdmi1" "$(jq -r '.outputs[1].description' <<<"$st")" "description falls back to the node name"
S set 52; assert_eq "set-default 52" "$(cat "$SD/wpctl.log")" "set → wpctl set-default"
S set abc 2>/dev/null; assert_eq 2 $? "set needs a numeric id"
: >"$SD/test.wav"
LOUNGE_TEST_SOUND="$SD/test.wav" S test; assert_eq "$SD/test.wav" "$(cat "$SD/play.log")" "test plays the test sound"
LOUNGE_TEST_SOUND=/nonexistent S test 2>/dev/null; assert_eq 1 $? "missing test sound → exit 1"
assert_eq '{"available":false}' "$(LOUNGE_PW_DUMP=/nonexistent lounge-sound status)" "no PipeWire → available:false"
LOUNGE_PW_DUMP=/nonexistent lounge-sound test 2>/dev/null; assert_eq 3 $? "no PipeWire → exit 3"

summary
