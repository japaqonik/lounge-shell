# shellcheck shell=bash
# Tour: settings, Wi-Fi panel (view only: nothing on the real network is
# changed; the Forget dialog is cancelled) and the console.
home; home
act up left accept; need_view settings
sleep 1.5
shot "Settings: Wi-Fi first, Console before About"
act pageUp accept
sleep 3
shot "Wi-Fi panel: status, on/off, networks"
act down accept
[ "$(q .settings.wifi.dialog)" = forget ] && shot "Enter on the connected network: Forget? (cancelled)"
act back
act back
[ "$(q .settings.picker)" = "" ] || { echo "ABORT: Wi-Fi panel still open" >&2; home; exit 1; }
act pageDown up
act accept
shot "Console" 3
echo "status: $(status)" >&2
home; home
