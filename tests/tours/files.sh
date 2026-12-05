# shellcheck shell=bash
# Tour: file browser. Demo media lives in /tmp/lounge-demo on the Pi
# (tour.sh uploads a test video when ffmpeg is available on the laptop).
D=/tmp/lounge-demo
mkdir -p "$D/Music" "$D/Pictures" "$D/Videos" "$D/Empty folder"
[ -f "$D/Music/Tone 440 Hz (30 s).wav" ] || python3 - <<'PY'
import math, struct, wave
w = wave.open("/tmp/lounge-demo/Music/Tone 440 Hz (30 s).wav", "wb")
w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050)
w.writeframes(b"".join(struct.pack("<h", int(4000 * math.sin(2 * math.pi * 440 * i / 22050)))
                       for i in range(22050 * 30)))
w.close()
PY
cp -n /usr/share/info/gnupg-module-overview.png "$D/Pictures/diagram.png" 2>/dev/null
echo hello >"$D/notes.txt"
cp -n /usr/share/info/find.info.gz "$D/" 2>/dev/null

home; home
ipc dev browse "$HOME/Videos" >/dev/null; ready "$HOME/Videos"
shot "Files opens in the start folder (~/Videos)"
act back; ready "$HOME"
shot "Back (or ..) -> parent folder, the folder we came from is selected"
act back; ready /home; act back; ready /
shot "Up to / : no .. row at the top"
open_path "$D"; need_view files
shot "Demo folder: folders first, then all files; dimmed = no program"
goto notes.txt; act accept; need_view files
shot "notes.txt: Enter does nothing (no program for this type)"
if goto "Test pattern (30 s).mp4" 2>/dev/null || { goto Videos && act accept && ready "$D/Videos" && goto "Test pattern (30 s).mp4"; }; then
    shot "Video [V]"
    act accept
    shot "Enter: VLC plays the video" 4
    echo "status while playing: $(status)" >&2
    home; need_view files
    shot "Home: VLC closed, same folder and selection"
    act back; ready "$D"
fi
goto Music; act accept; ready "$D/Music"
act accept
shot "Music [A]: VLC plays the audio" 4
echo "status while playing: $(status)" >&2
home; need_view files
act back; ready "$D"; goto Pictures; act accept; ready "$D/Pictures"
shot "Image [I]"
act accept
shot "Enter: VLC shows the image (until Home)" 4
echo "status while showing: $(status)" >&2
home; need_view files
for _ in 1 2 3 4; do [ "$(q .files.dir)" = / ] && break; act back; sleep 0.3; done
ready /
goto root; act accept; ready /root
shot "Folder without permission: hint"
home
