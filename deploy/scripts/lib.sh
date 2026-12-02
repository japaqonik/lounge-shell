# shellcheck shell=bash
# Shared helpers for the dev-machine scripts: loads deploy/pi.env and wraps SSH.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEPLOY_DIR="$REPO_ROOT/deploy"
ENV_FILE="${LOUNGE_PI_ENV:-$DEPLOY_DIR/pi.env}"

if [ -t 1 ]; then
    _G=$'\e[32m'; _R=$'\e[31m'; _B=$'\e[34m'; _O=$'\e[0m'
else
    _G=""; _R=""; _B=""; _O=""
fi
ok()   { echo "  ${_G}ok${_O}   $*"; }
fail() { echo "  ${_R}FAIL${_O} $*"; }
info() { echo "${_B}==>${_O} $*"; }
die()  { echo "${_R}error:${_O} $*" >&2; exit 1; }

# Tools the dev machine needs for the Pi targets.
for _cmd in ssh scp rsync; do
    command -v "$_cmd" >/dev/null || die "'$_cmd' not found on this machine — install it first (Arch: sudo pacman -S openssh rsync; Debian: sudo apt install openssh-client rsync)"
done

if [ ! -f "$ENV_FILE" ]; then
    die "missing $ENV_FILE — copy deploy/pi.env.example to deploy/pi.env and set PI_HOST/PI_USER"
fi
# shellcheck source=deploy/pi.env.example
. "$ENV_FILE"

: "${PI_HOST:?PI_HOST not set in pi.env}"
: "${PI_USER:?PI_USER not set in pi.env}"
QS_CONFIG="${QS_CONFIG:-lounge}"
WAYLAND_DISPLAY_NAME="${WAYLAND_DISPLAY_NAME:-wayland-0}"
EXPECTED_SCALE="${EXPECTED_SCALE:-2}"
QS_REPO="${QS_REPO:-https://git.outfoxxed.me/quickshell/quickshell.git}"
QS_REF="${QS_REF:-v0.3.2}"
QS_CMAKE_OPTS="${QS_CMAKE_OPTS:-}"
QS_JOBS="${QS_JOBS:-3}"

PI="$PI_USER@$PI_HOST"
SSH_OPTS=(
    -o ControlMaster=auto
    -o "ControlPath=$HOME/.ssh/lounge-%r@%h:%p"
    -o ControlPersist=10m
    -o ConnectTimeout=8
)
RSYNC_RSH="ssh ${SSH_OPTS[*]}"
export RSYNC_RSH

# Command on the Pi without a tty.
pi_run() { ssh "${SSH_OPTS[@]}" "$PI" "$@"; }

# Command on the Pi with a tty (sudo prompts, interactive tools).
pi_tty() { ssh -t "${SSH_OPTS[@]}" "$PI" "$@"; }

# Command on the Pi with access to the graphical (Wayland) session.
pi_gui() {
    ssh "${SSH_OPTS[@]}" "$PI" \
        "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY='$WAYLAND_DISPLAY_NAME' PATH=\"\$HOME/.local/bin:/usr/local/bin:\$PATH\"; $*"
}

# Copy files to the Pi.
pi_put() { scp -q "${SSH_OPTS[@]}" "$@"; }
