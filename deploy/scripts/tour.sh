#!/usr/bin/env bash
# tour.sh <name>: runs tests/tours/<name>.sh on the Pi (drives the launcher,
# takes screenshots), fetches the shots to .local/shots/pi/<name>-<time>/ and
# builds report.png, a labelled contact sheet (needs ImageMagick).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

name="${1:-}"
tour="$REPO_ROOT/tests/tours/$name.sh"
[ -n "$name" ] && [ -f "$tour" ] || die "usage: make tour T=<name>; tours: $(cd "$REPO_ROOT/tests/tours" && ls ./*.sh | sed 's|^\./||; s|\.sh$||' | grep -v '^lib$' | xargs)"

# A test video for the files and background tours (generated once, if ffmpeg is installed).
if { [ "$name" = files ] || [ "$name" = background ]; } && command -v ffmpeg >/dev/null \
   && ! pi_run 'test -f "/tmp/lounge-demo/Videos/Test pattern (30 s).mp4"'; then
    clip="$REPO_ROOT/.local/test-clip.mp4"
    mkdir -p "$REPO_ROOT/.local"
    [ -f "$clip" ] || ffmpeg -loglevel error -y -f lavfi -i testsrc2=size=1280x720:rate=30 \
        -f lavfi -i sine=frequency=330 -t 30 -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest "$clip"
    pi_run 'mkdir -p /tmp/lounge-demo/Videos'
    pi_put "$clip" "$PI:/tmp/lounge-demo/Videos/Test pattern (30 s).mp4"
fi

pi_put "$REPO_ROOT/tests/tours/lib.sh" "$PI:/tmp/lounge-tour-lib.sh"
pi_put "$tour" "$PI:/tmp/lounge-tour-$name.sh"
info "tour $name"
pi_run "QS_CONFIG='$QS_CONFIG' WAYLAND_DISPLAY='$WAYLAND_DISPLAY_NAME' bash -c '. /tmp/lounge-tour-lib.sh; . /tmp/lounge-tour-$name.sh'" || fail "tour stopped early"

dest="$REPO_ROOT/.local/shots/pi/$name-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$dest"
scp -q "${SSH_OPTS[@]}" "$PI:/tmp/lounge-tour/*" "$dest/"
if command -v magick >/dev/null; then
    args=()
    while IFS='|' read -r f label; do args+=(-label "$f  $label" "$f.png"); done <"$dest/labels"
    (cd "$dest" && magick montage "${args[@]}" -tile 2x -geometry 960x540+12+12 \
        -background '#202020' -fill white -pointsize 22 report.png)
    ok "$dest/report.png"
else
    ok "$dest/ (install ImageMagick for report.png)"
fi
