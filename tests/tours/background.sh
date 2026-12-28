# shellcheck shell=bash
# Tour: an app in the background. Starts the browser with the demo video,
# hides it with Home (media paused), brings it back from the menu panel, and
# closes it with Close. Prints timings. Leaves nothing running.
VIDEO="/tmp/lounge-demo/Videos/Test pattern (30 s).mp4"
[ -f "$VIDEO" ] || { echo "ABORT: no demo video (ffmpeg on the laptop?)" >&2; exit 1; }
ms() { date +%s%3N; }
# wait_until <seconds> <cmd...>: polls every 0.1 s.
wait_until() {
    local t=$(($1 * 10)); shift
    for _ in $(seq "$t"); do "$@" && return 0; sleep 0.1; done
    return 1
}
has_window() { [ "$(q '.windows | length')" -gt 0 ]; }
players() { playerctl --all-players status 2>/dev/null | sort -u | xargs; }

home; home
need_view menu
shot "Menu: carousel, focus frame in the middle"

t0=$(ms)
ipc app launch browser "file://$VIDEO" >/dev/null
wait_until 40 has_window || { echo "ABORT: no browser window" >&2; home; exit 1; }
echo "cold start: window after $(( $(ms) - t0 )) ms" >&2
sleep 5
echo "players while playing: $(players)" >&2
shot "Browser playing the demo video"

t0=$(ms)
ipc app home >/dev/null
sleep 1
echo "Home: status $(status), windows $(ipc dev state | jq -c .windows), players: $(players)" >&2
shot "Home: browser hidden, dot on its tile, media paused"
act down
shot "Down: the app in the background (Return / Close)"

t0=$(ms)
act accept
echo "Return: status $(status) after $(( $(ms) - t0 )) ms, windows $(ipc dev state | jq -c .windows)" >&2
shot "Return: the browser is back as it was" 1
echo "players after Return: $(players)" >&2

ipc app home >/dev/null
sleep 1
act down right
shot "Close selected"
t0=$(ms)
act accept
wait_until 15 bash -c "[ \"\$($QS ipc call app status)\" = idle ]"
echo "Close: idle after $(( $(ms) - t0 )) ms (status $(status))" >&2
shot "Closed: dot and panel gone"
home
