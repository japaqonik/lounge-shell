#!/usr/bin/env bash
# One-time Raspberry Pi setup: packages, system files, autologin, labwc on tty1.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

# Package names verified on Raspberry Pi OS Lite Trixie (Debian 13), Qt 6.8.2.
PACKAGES=(
    # session and apps
    labwc wlr-randr vlc chromium grim jq rsync libinput-tools foot qt6ct
    # audio: PipeWire owns the HDMI card (it allows one client only) and mixes
    pipewire pipewire-pulse wireplumber pipewire-alsa
    # Home pauses media (MPRIS) before hiding the app
    playerctl
    # fonts: Lite ships none; "sans-serif"/"monospace" resolve to DejaVu
    fontconfig fonts-dejavu-core
    # Quickshell build (only the features enabled in build-quickshell.sh)
    git cmake ninja-build pkg-config ccache spirv-tools
    qt6-base-dev qt6-base-private-dev
    qt6-declarative-dev qt6-declarative-private-dev
    qt6-wayland-dev qt6-wayland-private-dev
    qt6-shadertools-dev qt6-svg-dev
    libwayland-dev wayland-protocols
    libcli11-dev libjemalloc-dev libdrm-dev
    # QML runtime modules and the SVG image plugin used by the launcher
    qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtqml-workerscript
    qml6-module-qt-labs-folderlistmodel qt6-svg-plugins qt6-wayland
)

info "installing packages on $PI (sudo password may be asked)"
pi_tty "sudo apt-get update && sudo apt-get install -y --no-install-recommends ${PACKAGES[*]}"

info "deploying system files"
"$(dirname "$0")/system.sh"

info "disabling Wi-Fi power saving and making the journal persistent"
# Wi-Fi power saving drops the Pi off the network after a while (seen on the
# Pi 5). A persistent journal keeps the logs of the boot before a crash/reboot;
# Raspberry Pi OS forces Storage=volatile in /usr/lib/systemd/journald.conf.d/
# (40-rpi-volatile-storage.conf), so override it, capped at 100 MB for the SD card.
pi_tty 'printf "[connection]\nwifi.powersave = 2\n" | sudo tee /etc/NetworkManager/conf.d/90-lounge-wifi-powersave.conf >/dev/null &&
    sudo mkdir -p /var/log/journal /etc/systemd/journald.conf.d &&
    printf "[Journal]\nStorage=persistent\nSystemMaxUse=100M\n" | sudo tee /etc/systemd/journald.conf.d/90-lounge-persistent.conf >/dev/null &&
    sudo systemd-tmpfiles --create --prefix /var/log/journal &&
    sudo systemctl restart systemd-journald &&
    sudo systemctl reload NetworkManager && sudo nmcli -t device reapply wlan0 >/dev/null 2>&1;
    /usr/sbin/iw dev wlan0 get power_save 2>/dev/null || true'

info "enabling console autologin (raspi-config B2)"
pi_tty 'sudo raspi-config nonint do_boot_behaviour B2'

info "adding labwc start to ~/.bash_profile (idempotent)"
pi_put "$DEPLOY_DIR/pi/profile/bash_profile.snippet" "$PI:/tmp/lounge-profile.snippet"
pi_run 'touch ~/.bash_profile
if ! grep -q "lounge-shell: start labwc" ~/.bash_profile; then
    # Keep ~/.profile semantics (bash ignores it when .bash_profile exists).
    if ! grep -q "\.profile" ~/.bash_profile && [ -f ~/.profile ]; then
        echo "[ -f ~/.profile ] && . ~/.profile" >> ~/.bash_profile
    fi
    cat /tmp/lounge-profile.snippet >> ~/.bash_profile
    echo "added"
else
    echo "already present"
fi
rm -f /tmp/lounge-profile.snippet'

ok "setup done. Next: make build-qs, make sync, then reboot the Pi (sudo reboot)"
