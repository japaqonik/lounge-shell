<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/logo-horizontal-dark.svg">
    <img src="branding/logo-horizontal-light.svg" alt="Lounge Shell" width="480">
  </picture>
</h1>

<p align="center"><b>A couch-friendly TV launcher for the Raspberry Pi 5</b></p>

<p align="center">
  <img src=".docs/img/menu.png" alt="The main menu on a TV: Browser, Files and Jellyfin tiles" width="800">
</p>

A small TV shell for a Raspberry Pi 5 and a 4K television, built on
[Quickshell](https://quickshell.org) and labwc. You drive it from the couch
with a USB air-mouse remote: arrow keys, Enter, Back and Home.

- Main menu with large app tiles (Browser, Files) plus Settings and Power in
  the corner.
- A console-style file browser over the whole file system. Videos, music and
  images open in VLC; the program for each file type is configurable.
- Chromium in a maximized window with tabs.
- One app at a time. Home pauses the media and hides the app behind the
  launcher; opening the same tile again brings it back at once, opening
  another one closes it first. Down on the menu shows the app in the
  background with Return and Close.
- Tiles in a carousel: the selected one always sits in the middle, under a
  fixed focus frame.
- Tiles for installed applications and Chromium web apps (Settings → Tiles).
- A settings screen: Wi-Fi (networks, password, forget, on/off), sound
  (output, test sound), display mode
  and scale (with a 15 s confirmation), start directory, browser start page,
  accent color, font size, and a full-screen console (foot).

The full specification is in [`.docs/lounge-spec.md`](.docs/lounge-spec.md).

## Repository layout

| Path | Contents |
|---|---|
| `shell/` | QML launcher, synced to `~/.config/quickshell/lounge` on the Pi |
| `shell/config.js` | Default configuration: apps, keys, theme, paths |
| `deploy/scripts/` | Scripts the Makefile runs on the dev machine |
| `deploy/pi/` | Files installed on the Pi: labwc config, systemd unit, helper scripts |
| `branding/` | Logo files and app icons ([usage](branding/README.md)) |
| `tests/` | Local test suite (`make check`) and the Pi IPC test |

Run `make help` to list all commands.

## Local development (no Pi needed)

You need Quickshell (tested with 0.3.2), `jq` and, optionally, `shellcheck`.

```sh
make local     # run the launcher in a window (dev mode: fake apps, power off disabled)
make check     # lint + unit tests + headless IPC and UI tests (screenshots in .local/shots/)
```

Dev mode (`LOUNGE_DEV=1`) keeps settings in `.local/settings.json` and
replaces the power commands with no-ops. It also enables a `dev` IPC target:

```sh
quickshell -p shell ipc call dev action down     # up/down/left/right/accept/back/pageUp/pageDown/home
quickshell -p shell ipc call dev state           # JSON with the current UI state
quickshell -p shell ipc call dev shot /tmp/a.png # screenshot
quickshell -p shell ipc call app launch fake 10  # a fake app (sleep 10)
quickshell -p shell ipc call app home
```

## Raspberry Pi installation

Requirements: Raspberry Pi OS Lite 64-bit **Trixie** with SSH enabled, and a
user that can `sudo`.

Dev machine: `ssh`, `scp` and `rsync` (the Pi targets check for them).

1. On the dev machine: `cp deploy/pi.env.example deploy/pi.env`, then set
   `PI_HOST` and `PI_USER`.
2. `make setup`: installs packages, deploys labwc, the systemd unit and the
   helper scripts, enables console autologin, and starts labwc on tty1.
3. `make build-qs`: builds Quickshell `QS_REF` (v0.3.2) on the Pi. This takes
   a while. If the build runs out of memory, lower `QS_JOBS`.
4. `make sync`, then reboot the Pi (`make ssh`, `sudo reboot`).
5. `make smoke` and `make test` should both pass.

The first run on the Pi must check every **[VERIFY-PI]** item in the spec
(§17 lists the risks).

### Daily workflow

```sh
make watch   # terminal 1: sync shell/ on every save; QML hot-reloads, a .js change restarts the launcher
make logs    # terminal 2: launcher log
make shot    # screenshot of the TV to shot-<time>.png
make tour T=files  # scripted walk through a view, screenshots to .local/shots/pi/…/report.png
make system  # after changing deploy/pi/* (add `make session` for labwc autostart)
```

## Remote keys

The default mapping is in `shell/config.js` → `keys`, using Qt key names:

| Action | Keys |
|---|---|
| Move | `Up` `Down` `Left` `Right` |
| Accept | `Return` `Enter` `Space`, left mouse button (`MouseLeft`) |
| Back | `Escape` `Backspace` `Back` (XF86Back), right mouse button (`MouseRight`) |
| Page | `PageUp` `PageDown` |
| Home | `XF86HomePage`, a global labwc keybind (`deploy/pi/labwc/rc.xml`). Emergency: `Alt+Home` |

Mouse buttons work like keys: `MouseLeft`, `MouseRight`, `MouseMiddle`,
`MouseBack`, `MouseForward`. A mapped click acts on the highlighted item, not on
the item under the pointer, so an air mouse whose OK button sends a left click
behaves like Enter. Moving the pointer over an item still moves the highlight
(a resting pointer never does, even when the list scrolls under it).

To find out what your remote sends, run `make keys` and press its buttons.
`libinput` prints the key name, e.g. `KEY_HOMEPAGE (172)`, or `BTN_LEFT` for
a mouse button.

If a button sends something else, you have two options:

- **Launcher keys:** add the key's Qt name to `keys` in `config.js`, or
  override the mapping in `~/.config/lounge/settings.json`:
  `{"keys": {"back": ["Escape", "Back", "Menu"]}}`.
- **Home:** change the `XF86HomePage` keybind in `rc.xml` and run
  `make system`.

To remap the key itself system-wide, use [`keyd`](https://github.com/rvaiya/keyd)
(`sudo apt install keyd`):

```ini
# /etc/keyd/remote.conf
[ids]
*

[main]
# example: make the remote's menu key act as Back (Escape)
compose = esc
```

You can also use a udev hwdb entry
(`/etc/udev/hwdb.d/90-remote.hwdb`, then `sudo systemd-hwdb update && sudo udevadm trigger`).

## Configuration

Changes are layered, and each layer overrides the one above it:

1. `shell/config.js`: defaults, deployed with the code.
2. `~/.config/lounge/settings.json` on the Pi: written by the Settings
   screen, never overwritten by a deploy, reloaded live when edited. Any key
   from `config.js` can be overridden here. Objects merge; arrays replace.

Examples:

```json
{
  "browser": { "startUrl": "https://example.org" },
  "theme": { "accent": "#ff9800" },
  "ui": { "background": "/home/pi/Pictures/wall.jpg" }
}
```

To add a tile for an installed application, use Settings → Tiles: it lists
the programs and Chromium web apps that have a `.desktop` file. A web app
(for example Jellyfin) is installed in the launcher's browser: open the site,
then menu → Cast, save and share → Install page as app. It then shows up in
Settings → Tiles and starts full-screen with the browser's dark mode and scale.

For a tile with a hand-written command, add one entry to `apps` in
`config.js`. You do not need to change any QML.

```js
{ id: "youtube", label: "YouTube", icon: "youtube",
  cmd: ["lounge-chromium", "--kiosk", "--ozone-platform=wayland", "--user-data-dir=$HOME/.config/lounge/chromium-yt"],
  args: ["https://www.youtube.com"] }
```

### File types

The file browser lists every file. A file opens only if its extension belongs
to a type in `files.types` that has an `open` command. Other files are dimmed
and Enter does nothing. The defaults are video, music and images, each with
its own icon, all opened with VLC. `{file}` in the command is replaced with
the path. Without `{file}`, the path is appended. In `settings.json` the list
replaces the defaults, so copy the defaults you want to keep:

```json
{ "files": { "types": [
  { "id": "video", "label": "Video", "icon": "film", "extensions": ["mkv", "mp4"],
    "open": ["vlc", "--fullscreen", "--play-and-exit"] },
  { "id": "image", "label": "Image", "icon": "image", "extensions": ["jpg", "png"],
    "open": ["imv", "-f", "{file}"] },
  { "id": "text", "label": "Text", "icon": "file", "extensions": ["txt"] }
] } }
```

The last entry has no `open`, so text files are listed but do not open.

VLC and the console are drawn `ui.appScale` times bigger (default 2), like the
browser with `browser.uiScale`. In commands, `{appScale}` becomes that value
and `{appScale*16}` becomes 16 times it (used for the console font size).
VLC is dark through qt6ct (`deploy/pi/qt6ct/qt6ct.conf`, deployed by
`make system`). Icons: `file`, `film`,
`music`, `image`, or any name from `shell/assets/icons/`.

## Troubleshooting

See the table in the spec (§11.8). The most common problems:

- **Home does nothing:** run `make keys` to check the key code, then check the
  `rc.xml` syntax. `Alt+Home` stops the app as a fallback.
- **`ipc call` connection error:** the launcher is not running. Check it with
  `make logs` and `make restart`.
- **Black screen after a display change:** wait 15 s and the old setting comes
  back.
