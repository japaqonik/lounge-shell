# shellcheck shell=bash
# Tour: settings. Changes nothing on the Pi: the Wi-Fi Forget dialog and the
# Tiles picker are cancelled; only the test sound is played.
home; home
act up up up left accept; need_view settings
sleep 1.5
shot "Settings: Wi-Fi, Sound, ..., Tiles, Console, About"
act pageUp accept
sleep 3
shot "Wi-Fi panel: status, on/off, networks"
act down accept
[ "$(q .settings.wifi.dialog)" = forget ] && shot "Enter on the connected network: Forget? (cancelled)"
act back
act back
[ "$(q .settings.picker)" = "" ] || { echo "ABORT: Wi-Fi panel still open" >&2; home; exit 1; }
act down accept
sleep 1
shot "Sound: test sound and outputs (default checked)"
[ "$(q .settings.pickerOption)" = test ] || { echo "ABORT: test sound not selected" >&2; home; exit 1; }
act accept
shot "Play test sound (toast; listen on the TV)" 0.3
sleep 2
echo "sound toast: $(q .toast)" >&2
act pageDown up up accept
sleep 2
shot "Tiles: installed apps and web apps (cancelled)"
echo "tiles: $(q '.settings.pickerLabels | join(" | ")')" >&2
act back
[ "$(q .settings.picker)" = "" ] || { echo "ABORT: Tiles picker still open" >&2; home; exit 1; }
act down
act accept
shot "Console" 3
echo "status: $(status)" >&2
home; home
