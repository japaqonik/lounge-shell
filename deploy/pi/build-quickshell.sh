#!/usr/bin/env bash
# Runs ON THE PI (uploaded by `make build-qs`). Builds and installs Quickshell.
set -euo pipefail

: "${QS_REPO:=https://git.outfoxxed.me/quickshell/quickshell.git}"
: "${QS_REF:=v0.3.2}"
: "${QS_JOBS:=3}"
: "${QS_CMAKE_OPTS:=}"
# Features the launcher does not use. Disabling them drops their build
# dependencies (cpptrace, Vulkan/GBM/EGL, PipeWire, PAM, polkit, xcb) and cuts
# the build time. QS_CMAKE_OPTS comes after, so it can turn any of them back on.
LEAN_OPTS="-DCRASH_HANDLER=OFF -DX11=OFF -DI3=OFF -DHYPRLAND=OFF -DSCREENCOPY=OFF
 -DSERVICE_PIPEWIRE=OFF -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DSERVICE_GREETD=OFF
 -DSERVICE_UPOWER=OFF -DSERVICE_STATUS_NOTIFIER=OFF -DSERVICE_MPRIS=OFF
 -DSERVICE_NOTIFICATIONS=OFF -DBLUETOOTH=OFF -DNETWORK=OFF"
SRC="$HOME/src/quickshell"

mkdir -p "$HOME/src"
if [ -d "$SRC/.git" ]; then
    git -C "$SRC" fetch --tags --force origin
else
    git clone "$QS_REPO" "$SRC"
fi
git -C "$SRC" checkout --force "$QS_REF"
git -C "$SRC" submodule update --init --recursive

# shellcheck disable=SC2086  # the option lists are intentionally word-split
cmake -S "$SRC" -B "$SRC/build" -GNinja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_C_COMPILER_LAUNCHER=ccache \
    -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
    -DDISTRIBUTOR="lounge-shell" \
    $LEAN_OPTS $QS_CMAKE_OPTS

cmake --build "$SRC/build" -j "$QS_JOBS"
sudo cmake --install "$SRC/build"

git -C "$SRC" rev-parse HEAD >"$HOME/.lounge-quickshell.rev"
echo "Quickshell $(git -C "$SRC" describe --tags --always) installed"
