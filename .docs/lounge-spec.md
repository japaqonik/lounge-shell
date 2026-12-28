# Lounge Shell — Technical Specification

**Lounge Shell** is a small, custom TV shell for a 4K television, built on
[Quickshell](https://quickshell.org) and running on a Raspberry Pi 5. It is
operated exclusively with a remote (a USB "air mouse"): arrow keys, Enter, Back
and Home. The name combines *lounge* (living room, a place to relax) and
*shell*: everything must be comfortable to use from the couch.

Technical identifiers (service, scripts, config directories) use the short form
`lounge`. The repository is called `lounge-shell`.

This document is the source of truth for the implementation. It supersedes the
original (Polish) draft. Statements marked **[VERIFY-PI]** are assumptions that
can only be confirmed on the target hardware/OS and must be checked during the
first full test run on the Pi (see §14).

> Working rule: do not guess APIs. Everything Quickshell-related (QML types,
> properties, signals, CMake options) is verified against the documentation,
> the sources, or the installed `.qmltypes` files. §15 lists what has been
> verified against Quickshell 0.3.2.

---

## Table of contents

1. Goals and scope
2. Environment
3. Architecture
4. Input
5. Launching applications, single-instance lock, Home
6. File browser
7. Main menu and power dialog
8. Settings screen
9. Configuration and theme
10. Scaling and 4K
11. Development and deployment pipeline (laptop → SSH → Pi)
12. Local development mode (laptop)
13. Testing
14. Acceptance criteria
15. Verified APIs and resolved decisions
16. Work plan
17. Risks and open questions

---

## 1. Goals and scope

### 1.1 MVP features

| # | Feature | Summary |
|---|---|---|
| F1 | Main menu | Two large application tiles (Browser, Files) and small round icons in the top-right corner (Settings, Power) next to a clock. |
| F2 | File browser | Console-style directory listing navigated with the arrow keys. |
| F3 | Playback | Selecting a video file launches VLC in fullscreen. |
| F4 | Browser | Chromium in a maximized window with tabs (not kiosk), so several pages can be open. Home hides it (5.4). |
| F5 | One app at a time | Either the browser or VLC, never both and never two instances, even after a launcher restart. |
| F6 | Home | The Home button pauses media and hides the running application behind the launcher; it is closed when another app is opened or with Close on the menu (5.4). Back belongs to the application (browser history) and to launcher navigation. |
| F7 | Settings screen | Display (mode, scale), start directory, browser start page, theme, system info. |
| F8 | Configuration | Appearance and the application list are configurable without touching QML. |
| F9 | State preservation | After an application exits, the launcher shows the same view, directory and selection as before. |

### 1.2 Out of scope

- Media library, artwork, metadata, playlists, subtitles management.
- Multiple users, phone remote control.
- IR remotes and HDMI-CEC (input is the USB air mouse only: keyboard + mouse).
- On-screen keyboard (arbitrary URLs are set by editing `settings.json`).

---

## 2. Environment

| Item | Value |
|---|---|
| Target hardware | Raspberry Pi 5, 4K TV over HDMI |
| Target OS | Raspberry Pi OS Lite (64-bit), **Trixie** (Debian 13; ships Qt 6.8). Bookworm (Qt 6.4) is too old for current Quickshell (needs Qt ≥ 6.6). Verified: Trixie on the Pi 5 ships Qt 6.8.2 and labwc 0.20.2 (backports). |
| Compositor | **labwc** (Wayland, wlroots-based) |
| Shell | **Quickshell**, built from source on the Pi, pinned to tag `v0.3.2` (`QS_REF`) |
| Player | VLC |
| Browser | Chromium (default on Pi OS). Firefox is supported through config only. |
| Input | USB air mouse: keys (arrows, Enter, Esc/Back, Home) and pointer |
| Dev machine | Linux (primary; macOS/WSL for the SSH pipeline only). Needs `ssh`, `rsync`, `make`, `inotify-tools` (watch mode). Optional for local mode: Quickshell, `jq`. |

### 2.1 Why labwc and not Cage

- labwc supports `wlr-output-management`, so output mode and scale are set with
  one command (`wlr-randr`) and apply to every client — essential for 4K.
- Cage is simpler but has no usable output scaling.
- The launcher is a regular toplevel window (`FloatingWindow`), not a
  `PanelWindow`, so it does not depend on layer-shell. labwc maximizes it and
  strips decorations through a window rule, so it covers the whole screen while
  application windows can still stack above it.

---

## 3. Architecture

```
tty1 (autologin) ──► ~/.bash_profile snippet ──► exec labwc
                                                  ├─ autostart: import env into systemd --user
                                                  ├─ autostart: lounge-apply-display    (mode + scale from settings.json)
                                                  ├─ autostart: systemctl --user restart lounge.service
                                                  ├─ keybind XF86HomePage → quickshell -c lounge ipc call app home
                                                  ├─ keybind Alt+Home     → lounge-stop   (emergency)
                                                  ├─ keybind Alt+F4       → close focused window
                                                  └─ window rule: every window undecorated + maximized

lounge.service (systemd --user) ──► quickshell -c lounge          (launcher, one fullscreen window)
                                      ├─ lounge-run --detach <id> <cmd...>   (start app in its own session)
                                      ├─ lounge-wait                          (blocks until the app exits)
                                      ├─ lounge-status / lounge-stop
                                      └─ lounge-apply-display / lounge-info
```

The launcher is a single full-screen window. Applications are started through
the `lounge-run` wrapper and appear above it. When the application process ends
the compositor focuses the launcher again and it returns to the previous view.

### 3.1 Process model (why `--detach` + `lounge-wait`)

Quickshell hot-reloads the configuration by creating a new generation of QML
objects. A `Process` object that is destroyed may take its child process with it.
To make hot reload (and launcher crashes) safe while VLC is playing:

1. `lounge-run --detach <id> <cmd...>` checks the lock, re-executes itself in a
   new session (`setsid`), waits until the detached wrapper has written its PID
   file, and exits `0` (started), `99` (lock busy) or another non-zero code
   (failed to start).
2. The launcher then runs `lounge-wait`, which simply blocks on the lock
   (`flock`) until the wrapper releases it — i.e. until the application exits.
3. If the launcher is reloaded or restarted, the waiter may die, but the app does
   not. The new launcher generation calls `lounge-status`, sees `running:<id>`,
   adopts the state (RUNNING) and starts a new `lounge-wait`.

Restarting `lounge.service` (not a hot reload) kills the whole cgroup, including
the running application (`KillMode=control-group`). This is intended: a service
restart is a "clean slate".

### 3.2 Repository layout

```
lounge-shell/
├── Makefile                     # all developer commands (§11, §12, §13)
├── README.md                    # installation, daily workflow, key remapping
├── .gitignore                   # deploy/pi.env, .local/, shot-*.png
├── .docs/lounge-spec.md         # this document (.docs/img/: README screenshot)
├── shell/                       # QML; synced to ~/.config/quickshell/lounge on the Pi
│   ├── shell.qml                # entry point: window, view switching, key dispatch, overlays, dev IPC
│   ├── VERSION                  # launcher version shown in Settings → About
│   ├── config.js                # default configuration (apps, video, keys, ui, theme, dev, ...)
│   ├── Config.qml               # singleton: config.js defaults deep-merged with settings.json
│   ├── Settings.qml             # singleton: reads/writes ~/.config/lounge/settings.json
│   ├── Theme.qml                # singleton: colors, fonts, sizes (derived from Config)
│   ├── AppRunner.qml            # singleton: process state machine, lock, adoption, `app` IPC
│   ├── KeyMap.js                # key name ↔ Qt.Key mapping, event → action
│   ├── MainMenu.qml             # tile carousel, corner icons, background-app panel
│   ├── WifiPanel.qml            # Wi-Fi status, on/off, networks, password and forget dialogs
│   ├── FileBrowser.qml          # file system listing, file types, position memory, pick mode
│   ├── Pointer.qml              # hover selects only on real pointer movement
│   ├── SettingsView.qml         # settings list and value pickers
│   ├── PowerDialog.qml          # Cancel / Restart / Power off
│   ├── ConfirmDisplayDialog.qml # 15 s "Keep this setting?" countdown
│   ├── components/              # Tile, RoundIcon, DialogButton, Modal, Icon, Logo (imported as `qs.components`)
│   ├── assets/icons/*.svg       # own white SVG icons (no icon font needed on the Pi)
│   └── assets/logo/*.svg        # chair and wordmark, used by components/Logo.qml
├── branding/                    # logo files, app icons, social preview (see branding/README.md)
├── deploy/
│   ├── pi.env.example           # Pi address, user, build options (copied to pi.env)
│   ├── scripts/                 # run on the dev machine: lib.sh, setup.sh, build-qs.sh, sync.sh,
│   │                            # watch.sh, system.sh, smoke.sh, test.sh, remote.sh (small commands)
│   └── pi/                      # files installed on the Pi
│       ├── build-quickshell.sh  # uploaded and run by `make build-qs`
│       ├── labwc/               # autostart, rc.xml
│       ├── systemd/             # lounge.service
│       ├── qt6ct/               # qt6ct.conf: dark Qt 6 palette for VLC
│       ├── bin/                 # lounge-run, lounge-wait, lounge-stop, lounge-status,
│       │                        # lounge-apply-display, lounge-info, lounge-wifi, lounge-chromium
│       └── profile/             # bash_profile snippet (start labwc on tty1)
└── tests/
    ├── lib.sh                   # tiny assertion helpers (no external test framework)
    ├── lint.sh                  # bash -n, shellcheck (optional), qmllint, rc.xml well-formedness
    ├── unit-bin.sh              # unit tests of deploy/pi/bin scripts (local, no GUI)
    ├── run-headless.sh          # starts an isolated offscreen instance with fixtures, runs a test
    ├── ipc-lock.sh              # single-instance test over IPC (local and on the Pi)
    └── ui-local.sh              # headless UI navigation test through the dev IPC target
```

---

## 4. Input

Everything must work with keys only; the pointer is an extra.

### 4.1 Actions and default keys

| Action | Default keys (Qt key names) |
|---|---|
| `up` / `down` / `left` / `right` | `Up`, `Down`, `Left`, `Right` |
| `accept` | `Return`, `Enter` (keypad), `Space`, `MouseLeft` |
| `back` | `Escape`, `Backspace`, `Back` (XF86Back), `MouseRight` |
| `pageUp` / `pageDown` | `PageUp`, `PageDown` |
| `home` | `HomePage` (XF86HomePage). Handled by labwc globally; the launcher also accepts it if it ever receives it (e.g. local mode). Fallback in labwc: `Alt+Home`. |

The mapping lives in one place: `config.js` → `keys`, as lists of Qt key names
(`Qt.Key_<name>`). XF86 aliases are accepted (`XF86Back`, `XF86HomePage`,
`BackSpace`). Mouse buttons are mapped the same way: `MouseLeft`, `MouseRight`,
`MouseMiddle`, `MouseBack`, `MouseForward` (many air mice send OK as a left
click). The README explains how to read the remote's key codes on the Pi
(`make keys`, i.e. `libinput debug-events --show-keycodes`) and how to remap
them with `keyd` or a udev hwdb entry.

### 4.2 Rules

- **Home is a global labwc keybind.** While VLC or the browser is focused the
  launcher receives no keys, so labwc runs `quickshell -c lounge ipc call app home`.
- **Back inside an application belongs to the application.** Chromium maps
  XF86Back to history back. VLC ignores it.
- **Single dispatch point.** `shell.qml` owns `Keys.onPressed`, translates the
  event to an action via `KeyMap.js` and calls `handleAction(action)` on the
  active view or the topmost dialog. A view returns `true` when it consumed the
  action.
- **Pointer.** `MouseArea`s on tiles, icons and rows only track hover: hover
  moves the selection. They accept no buttons, so every click reaches one
  full-window `MouseArea` under the views, which maps the button through
  `Config.keys` and calls the same `dispatch()` as a key. A click therefore
  acts on the highlighted item wherever the pointer is: pressing OK (left
  click) after moving with the arrows activates the highlighted item, not
  whatever lies under a stray pointer. Modal scrims block hover but let clicks
  through to the mapper. The wheel scrolls lists.
- **Hover needs real movement.** When a list reloads or scrolls under a
  resting pointer, Qt reports hover over the item now under it. `Pointer.qml`
  remembers the last pointer position in scene coordinates; hover selects only
  when it changed, so a parked air-mouse pointer cannot steal the selection.
- **Debounce after returning from an app.** For `input.debounceMs` (default
  300 ms) after an application exits, `accept` is ignored so that a held Enter
  key does not relaunch anything.
- **Visible selection.** The selected element always has a thick accent-colored
  border (and a slight scale-up for tiles).
- **Key autorepeat.** Arrow keys auto-repeat normally (fast scrolling in lists).

---

## 5. Launching applications, single-instance lock, Home

### 5.1 Helper scripts (installed to `~/.local/bin` on the Pi)

All scripts are POSIX-ish `bash`, `set -u`, no dependencies beyond coreutils,
`util-linux` (`flock`, `setsid`) and — for display/settings — `jq` and
`wlr-randr`. Runtime files live in `${LOUNGE_RUNTIME_DIR:-$XDG_RUNTIME_DIR}`
(the override exists for tests):

- `lounge.lock` — the lock file,
- `lounge.pid` — `"<wrapper pid> <app pid> <app id>"`.

**`lounge-run [--detach] <id> <command...>`**

- Takes an exclusive non-blocking lock (`flock -n`) on `lounge.lock` via a file
  descriptor held for the wrapper's lifetime. If the lock is busy it exits
  **99** — a second instance is impossible even after a launcher restart.
- Starts the command in the background **with the lock fd closed** (so a
  surviving child cannot keep the lock forever), writes the PID file, and waits.
- On SIGTERM/SIGINT/SIGHUP it forwards SIGTERM to the application and waits
  again (the first `wait` returns early when a trapped signal arrives).
- On exit removes the PID file and returns the application's exit code.
- `--detach`: pre-checks the lock (exit 99 if busy), starts
  `setsid lounge-run <id> <command...>` with stdio redirected to
  `${LOUNGE_LOG:-/dev/null}`, waits up to 3 s for the PID file to appear,
  then exits 0. If the detached wrapper dies before writing the PID file, exits
  with its exit code (or 1). The command is passed as an argument vector,
  never through a shell (spaces and non-ASCII characters in file names).

**`lounge-wait`** — blocks until the lock is free (`flock <lock> true`), then
exits 0. Exits 0 immediately if nothing is running.

**`lounge-stop [timeout-seconds]`** — reads the PID file; if missing or stale,
prints `idle` and exits 0. Otherwise sends SIGTERM to the wrapper, polls up to
3 s (default) for it to exit, then sends SIGKILL to the application's process
group (the wrapper runs in its own session, so this also kills browser
helper processes) and to the wrapper. Removes a stale PID file.

**`lounge-status`** — prints `idle` or `running:<id>`. Verifies the wrapper PID
is alive (`kill -0`) and cleans up a stale PID file.

**`lounge-apply-display [--list | <mode> <scale>]`**
- No arguments: reads `display.mode` and `display.scale` from
  `~/.config/lounge/settings.json` (`$LOUNGE_SETTINGS` override) with `jq`,
  defaulting to `3840x2160@30` and `2`.
- `<mode> <scale>`: applies the given values without touching settings
  (used by the settings screen for "try, then confirm").
- Picks the first enabled output from `wlr-randr`, applies
  `wlr-randr --output <out> --mode <WxH@R>Hz --scale <scale>`.
  `wlr-randr --mode` accepts `WIDTHxHEIGHT[@RATE[Hz]]`; settings store the
  mode without the `Hz` suffix. If the exact refresh rate is not offered,
  falls back to the closest mode with the same resolution.
- `--list`: prints one available mode per line, `WxH@R` with the refresh rate
  rounded to an integer, de-duplicated, highest resolution first. Uses
  `wlr-randr --json` when available (wlr-randr ≥ 0.4), otherwise parses the
  text output.
- Exits 2 when `wlr-randr` or a Wayland output is unavailable (local mode).

**`lounge-apps`** (Python) — `list` prints the installed applications from
`.desktop` files (`$XDG_DATA_HOME/applications`, then `$XDG_DATA_DIRS`; user
entries override system ones): `{id, name, cmd, icon, pwa}`. Skips
NoDisplay/Hidden/terminal entries; drops Exec field codes; resolves the icon
(hicolor sizes, pixmaps). Chromium web apps (`--app-id=`) run through
`lounge-chromium` with the browser options plus `--start-fullscreen`
(`{uiScale}` replaced by the launcher). A PWA installed in the launcher's
Chromium profile (menu → Install) gets a `.desktop` file and appears here.
`LOUNGE_APPS_DIRS` replaces the XDG dirs in tests.

**`lounge-pause`** — `playerctl --all-players pause` (Home, before the app is
hidden); always exits 0, so a missing playerctl or no player is not an error.

**`lounge-sound`** — PipeWire outputs: `status` (`pw-dump` JSON → `{available,
default, outputs: [{id, name, description, default}]}`), `test` (`pw-play` of
`/usr/share/sounds/alsa/Front_Center.wav`), `set <id>` (`wpctl set-default`).

**Audio.** The HDMI ALSA device of the Pi accepts **one client at a time**
(a second `aplay -D default` fails with "device busy") and needs the TV to be
on. With Chromium and VLC opening it directly, a browser started while
anything else held the card (a closing previous instance, VLC) played
silently until restarted. PipeWire (with pipewire-pulse for Chromium and VLC,
pipewire-alsa for ALSA programs) is the only client of the card, mixes the
programs and reconnects when the TV comes back. Volume stays with the TV.

**Output hotplug.** A TV that is switched off disappears as an output (Qt
logs "There are no outputs - creating placeholder screen"). When it comes back,
labwc enables it with its preferred mode (4K@60 on the LG, which shows "no
signal" through the current cable) and scale 1. `shell.qml` watches
`Quickshell.screens`; when a named output appears it runs
`lounge-apply-display` (settings.json values) after 1.5 s. Verified on the Pi
by `wlr-randr --off` / `--on --preferred --scale 1`: 4K@60 ×1 → 4K@30 ×2.
This also covers booting with the TV off.

**`lounge-wifi`** — NetworkManager front end with JSON output: `status`
(`{available, radio, device, ssid, signal, ip}`), `list` (rescans if the last
scan is old; one entry per SSID: `{ssid, signal, secure, inUse, saved}`),
`connect <ssid>` (saved profile → `nmcli con up`, otherwise `nmcli dev wifi
connect`), `connect <ssid> --password-stdin` (drops a stale saved profile
first), `forget <ssid>`, `radio on|off`. Exit 1 with nmcli's message on
stderr, 3 when nmcli is missing (`status` then prints `{"available":false}`).
Parses terse nmcli output (escaped `:`) with `LC_ALL=C`. `LOUNGE_NMCLI`
replaces nmcli; `tests/fake-nmcli` is a stateful fake for the tests.

**`lounge-info`** — prints `key=value` lines: `hostname`, `ip` (first global
IPv4 address), `quickshell` (`quickshell --version` first line),
`qs_rev` (content of `~/.lounge-quickshell.rev` if present).

### 5.2 State machine (`AppRunner`)

```
            launch(app) ok            app exited / lounge-stop
   IDLE ───────────────────► RUNNING ───────────────────────────► IDLE
    ▲  │                        │
    │  └─ launch(): busy → return false (also while STARTING)
    │
    └── startup/reload: lounge-status says running:<id> → adopt → RUNNING
```

Internally there is a short `STARTING` phase between calling
`lounge-run --detach` and its exit. `busy` is `true` in STARTING and RUNNING,
so a rapidly repeated Enter cannot start two applications.

`AppRunner` (singleton) API:

| Member | Description |
|---|---|
| `currentApp: string` | Application id, empty when idle |
| `phase: string` | `idle`, `starting`, `running` (on screen), `hidden` (behind the launcher), `closing` |
| `busy: bool` | `currentApp !== ""` |
| `foreground: bool` | `starting` or `running`: the launcher ignores keys and shows "Running: …" |
| `background: bool` | `hidden` or `closing`: the launcher works normally |
| `launch(appId, argv): bool` | Starts `lounge-run --detach appId argv...`; returns `false` if busy |
| `launchById(appId, arg): bool` | The hidden app itself (same id, no argument) → `restore()`. Otherwise builds argv from `Config.apps` (see 5.3); with an app in the background it is closed first and the new one starts when it has exited (toast "Closing X…") |
| `openFile(path)` | Like `launchById` for the file's type, always a new start |
| `home()` | `running` → `hide()`; `starting` → cancels the start; otherwise emits `goHome()` |
| `hide()` | `lounge-pause` (MPRIS pause of all players via `playerctl`), minimizes the app's windows (`ToplevelManager`, every toplevel except the launcher); phase `hidden`, the launcher keeps its view |
| `restore()` | Un-minimizes and activates the windows; phase `running` |
| `close()` | `hidden` → asks the app's windows to close, `lounge-stop` if it still runs after `input.closeGraceMs` (5 s); no windows → `lounge-stop` at once. Called again while closing → `lounge-stop` at once |
| `signal finished(appId, exitCode)` | Application ended (any reason) |
| `signal failed(appId, reason)` | Start failed (e.g. command not found); the UI shows a toast |
| `signal goHome()` | Launcher must show the main menu |
| `signal closing(appId)` | A hidden app is closed to start another one |

After a launcher restart the adopted app is `hidden` when all its windows are
minimized. IPC `app status` prints `running:<id>` (also while starting),
`hidden:<id>`, `closing:<id>` or `idle`; IPC `app close` is `close()`.

IPC target `app` (verified against Quickshell 0.3.2):

```
quickshell -c lounge ipc call app home
quickshell -c lounge ipc call app status              # → idle | running:<id>
quickshell -c lounge ipc call app launch <id> <arg>   # → true | false
```

### 5.3 Application commands

`launchById(appId, arg)`:

| `appId` | argv |
|---|---|
| a file type id (`video`, `audio`, `image`, …) | the type's `open` command with the file path (`arg`), see §6.2 |
| any app with `cmd` in `Config.apps` | `cmd + [arg or browser start URL or app.args...]` |
| `fake` | `["sleep", arg]` — only when `Config.dev.fakeApps` is true (pipeline tests) |

Defaults (`config.js`):

| App | Command (after `lounge-run <id>`) |
|---|---|
| VLC (video) | `env QT_SCALE_FACTOR={appScale} QT_QPA_PLATFORMTHEME=qt6ct vlc --fullscreen --play-and-exit --no-video-title-show --no-qt-privacy-ask <path>` |
| Console | `foot --fullscreen --app-id=lounge-console --font=monospace:size={appScale*16}` |
| Browser | `lounge-chromium --start-maximized --ozone-platform=wayland --user-data-dir=$HOME/.config/lounge/chromium --no-first-run --disable-session-crashed-bubble --noerrdialogs --password-store=basic --force-dark-mode --force-device-scale-factor={uiScale} <url>`; `{uiScale}` is replaced with `browser.uiScale` (default 2: the browser UI, which page zoom cannot enlarge, is twice the launcher scale; on the Pi the factor multiplies the output scale and stops growing above 3) |

`$HOME` and `~` in commands are expanded by `Config` (not by a shell).
`{appScale}` is replaced with `ui.appScale` (default 2) and `{appScale*N}` with
N times it, rounded (font sizes): VLC (Qt 6, native Wayland, no Xwayland on
the Pi) ignores the output scale and draws its menus and controls at 4K size
without `QT_SCALE_FACTOR`; foot follows the output scale but its default size
is too small from the couch. Verified on the Pi: `QT_SCALE_FACTOR=2` doubles
VLC's interface.

VLC 3 has no dark mode (VLC 4 has one, but it is not packaged). The
Raspberry Pi OS build of VLC 3 uses **Qt 6** (`vlc-plugin-qt` depends on
`libqt6gui6`; it searches `qt6/plugins/platformthemes`), so its interface
takes the palette from qt6ct: `QT_QPA_PLATFORMTHEME=qt6ct` plus
`deploy/pi/qt6ct/qt6ct.conf` (Fusion style, qt6ct's "darker" colors),
deployed to `~/.config/qt6ct/` by `make system`. Only VLC sets the variable.
UI scaling of both apps comes from the compositor (§10), not from
`--force-device-scale-factor`.

A dedicated `--user-data-dir` keeps Chromium from handing the window to an
already-running browser process and exiting immediately. **[VERIFY-PI]** that
the Chromium process lives until its window is closed (Pi OS ships a
`chromium` wrapper script; the wrapper must `exec` the real binary).

### 5.4 Home flow

1. User presses Home on the remote.
2. labwc runs `quickshell -c lounge ipc call app home`.
3. App on screen → media players are paused (`lounge-pause`, MPRIS: Chromium,
   web apps and VLC) and its windows minimized; the launcher shows the view it
   showed before the launch (directory and selection preserved). The app keeps
   running: its tile brings it back as it was (no reload); a different tile or
   file closes it first. The tile shows a dot; Down on the main menu opens the
   background-app panel with **Return** and **Close**.
4. Closing (Close, or another app) → close its windows (graceful exit, so
   Chromium saves cookies and settings; SIGTERM makes it skip that),
   `lounge-stop` as the fallback.
5. Nothing on screen → launcher goes to the main menu from any view, closing
   any dialog.
6. Launcher unresponsive → `Alt+Home` runs `lounge-stop` directly; `Alt+F4`
   closes the focused window.

---

## 6. File browser

### 6.1 Data source

One `find <dir> -mindepth 1 -maxdepth 1 -printf "%Y\t%f\n"` per folder, run
through `sh -c` by a `Process` (`%Y` gives the target type of symlinks, so
links to folders are folders). The output starts with `=<dir>`: an answer for
a folder the user has already left is recognised and dropped, and a request
made while one is running is queued. `!missing` and `!denied` lines report a
folder that does not exist or cannot be read. In the start directory the same
call lists the sub-folders of the mount roots (`u<TAB>path` lines).

`FolderListModel` was used first and dropped: before its `folder` is set it
lists the process's working directory, and for an empty folder it can keep the
previous listing, so an empty `~/Videos` showed unrelated folders.

### 6.2 File types

`Config.files.types` is an ordered list; the first type whose `extensions`
contain the file's extension (case-insensitive) wins:

```js
{ id: "video", label: "Video", icon: "film", extensions: ["mkv", ...], open: ["vlc", ...] }
```

- `icon` is the small icon in front of the name (`file`, `film`, `music`,
  `image`, …; default `file`).
- `open` is the command. `{file}` in any argument is replaced with the path;
  without `{file}` the path is appended. An empty or missing `open` means the
  type is shown but cannot be opened.
- Defaults: video, audio (`A`) and image (`I`), all opened with VLC (images
  with `--image-duration=-1`: shown until Home).
- The running app id is the type id (`lounge-status` → `running:video`).
- More types: add entries in `settings.json` (the array replaces the default
  list, so copy the defaults you want to keep).

### 6.3 Behaviour

- The whole file system can be browsed.
- Start directory: `Settings → startDir` (`files.startDir`), default
  `~/Videos`. If it does not exist, the home directory is used and a hint is
  shown.
- First row is `↑ ..` (parent folder), except in `/`.
- In the start directory, rows for removable media follow `..`: every
  sub-directory of the mount roots (`/media/<user>`, `/run/media/<user>`) is
  shown with a USB drive icon.
- Then folders (`[D]`), then **every** file, each group in case-insensitive
  natural order (`e2` before `e10`). Files of a type with a program are shown
  normally with the type icon; other files are dimmed, and the line under the
  list says "no program set for this file type". Hidden entries are hidden
  unless `files.showHidden`.
- `..` and `back` go to the parent folder; the folder we came from is
  selected. `back` in `/` returns to the main menu. Entering a USB mount and
  going back leads to the mount root (it is a real path), not to the start
  directory.
- `accept` on a folder → enter it. On a file with a program →
  `AppRunner.openFile(path)`. On any other file → nothing.
- A folder that cannot be read shows "No permission to open this folder" and
  only `..`.
- `home` → main menu (state is kept; opening Files again restores the folder
  and re-reads it).
- **Position memory**: for each visited folder the selected entry *name* is
  remembered (a map path → name) and restored when the folder is shown again,
  including after returning from VLC. If the name no longer exists, the
  previous index (clamped) is used.
- Header: breadcrumb path (`~` abbreviated). Footer: counts and key hints.
- Long names: middle elision in the list; the full name of the selected entry
  is shown in a separate line above the footer.
- Empty folder: message "Empty folder".
- `pageUp`/`pageDown` move by one visible page; `left`/`right` do nothing
  (reserved).

### 6.4 Pick mode (used by Settings → Start directory)

The same component with `pickMode: true`: only folders are listed and the
row after `..` is `[ Use this folder ]`. Accepting it emits `picked(path)`.
`..` goes to the parent folder; `back` cancels (returns to Settings).

### 6.5 Layout

Monospace font, one entry per row, a small SVG icon in front of each name
(up arrow, folder, USB drive, check mark for the pick row, the file type icon),
row height ≥ 1.6 × font size, strong highlight of the selected row (accent
border + tinted background), smooth scrolling that keeps the selection away from
the edges (`highlightRangeMode: ApplyRange`).

---

## 7. Main menu and power dialog

### 7.1 Layout

```
┌────────────────────────────────────────────────────┐
│  logo                            20:45   (⚙)  (⏻)  │   logo top-left; small round icons, top-right
│                                                    │
│                 ╔════════════════╗                 │
│    ┌──────────┐ ║ ┌────────────┐ ║ ┌──────────┐    │   carousel: the selected tile is
│    │ Browser ●│ ║ │   Files    │ ║ │ Jellyfin │    │   always in the middle, under a
│    └──────────┘ ║ └────────────┘ ║ └──────────┘    │   fixed focus frame; ● = in the
│                 ╚════════════════╝                 │   background
│     ┌──────────────────────────────────────┐       │
│     │ Browser  In the background  [Return] [Close] │   Down: background-app panel
│     └──────────────────────────────────────┘       │
└────────────────────────────────────────────────────┘
```

- Large tiles are **only for applications** (`Config.apps`). Default: Browser,
  Files. One row that scrolls under the fixed frame; side tiles are dimmed.
- Small round icons in the top-right corner next to the clock, order:
  clock, Settings, Power. Diameter ≥ 48 logical px (default 64).
- Optional background image (`ui.background`, path), otherwise a solid color.

### 7.2 Remote navigation

- Three focus zones: `tiles`, `corner` and `running`. `up` from the tiles moves
  to the corner row (restoring the last selected icon); `down` from the corner
  returns to the tiles (restoring the last tile). `down` from the tiles opens
  the background-app panel (only while an app is hidden); `up` or `back`
  closes it; it also closes when the app exits.
- `left`/`right` move within the active zone (tiles: the carousel scrolls).
- `accept` activates. `back` does nothing in the main menu.
- Mouse: a click on a side tile scrolls it to the middle, a click on the
  middle one opens it; the wheel scrolls the carousel.
- Activating a tile: `view: "files"` → file browser; `cmd` → `launchById(id)`.

### 7.3 PowerDialog

`accept` on the Power icon opens a modal dialog with three buttons:
**Cancel** (selected by default), **Restart**, **Power off**. `left`/`right`
move, `accept` acts, `back` = Cancel. Commands come from `Config.power`
(`["systemctl","reboot"]`, `["systemctl","poweroff"]`). In local dev mode they
are replaced by `["true"]` so testing never powers off the laptop.
**[VERIFY-PI]** that `systemctl poweroff` works without sudo for the active local
session on Pi OS (logind normally allows it); otherwise `make setup` installs a
polkit rule for the `lounge` user.

### 7.4 Clock

`SystemClock` (precision: minutes). `ui.clock` (bool) and `ui.clock24h` (bool).

---

## 8. Settings screen

A simple list (same navigation rules as the file browser). `accept` on an entry
opens its value picker (an inline list); `accept` in the picker applies, `back`
cancels. Changes are written to `~/.config/lounge/settings.json` and override
`config.js` defaults.

| Entry | Options | Notes |
|---|---|---|
| Sound | "Play test sound" and the PipeWire outputs (default checked; Enter makes one the default); the row shows the default output | through `lounge-sound`; volume stays with the TV |
| Wi-Fi | full-screen panel (8.2); the row shows the connected network, "Off" or "Not connected" | through `lounge-wifi` |
| Display mode | `lounge-apply-display --list` output (e.g. `3840x2160@60`, `3840x2160@30`, `1920x1080@60`); fallback to `Config.display.modes` when the list is unavailable | applied with confirmation (8.1) |
| Display scale | `1`, `1.25`, `1.5`, `2` | applied with confirmation (8.1) |
| Start directory | pick mode of the file browser | saves the path |
| Browser start page | `Config.browser.startPages` (label + URL) | arbitrary URL: edit `settings.json` |
| Accent color | presets from `Config.theme.accents` | live |
| Font size | Small / Medium / Large (0.85 / 1.0 / 1.2 × base) | live |
| Tiles | added tiles ("✕ Remove …") and installed applications not added yet ("+ …", web apps first) from `lounge-apps list` | saved as `tiles` in settings.json, shown after `apps` |
| Console | starts `Config.terminal.cmd` (default `foot --fullscreen`, 16 pt) as app id `terminal` | Home hides it like any app; needs a keyboard |
| About | launcher version, Quickshell version, hostname, IP address | read-only, from `lounge-info` |

### 8.1 Display change with confirmation

1. The new value is applied with `lounge-apply-display <mode> <scale>`
   (settings are **not** written yet).
2. `ConfirmDisplayDialog` asks "Keep this display setting?" with a 15 s
   countdown (`display.confirmSeconds`). Buttons: **Revert** (default) and
   **Keep**.
3. Keep → value saved to `settings.json`. Revert, `back` or timeout → the
   previous values are re-applied with `lounge-apply-display <old> <old>`.

This protects against a black screen after choosing a mode the TV does not
support (the user just waits 15 s).

### 8.2 Wi-Fi panel

`WifiPanel.qml`, a full view over Settings. Status line: connected network
and IP, "Wi-Fi is off", or the running action ("Connecting to …").

- First row: **Wi-Fi On/Off** (`lounge-wifi radio on|off`).
- Then the networks from `lounge-wifi list`: connected first, then by signal;
  one row per SSID with signal %, a lock for secured networks, and
  "Connected"/"Saved".
- `accept` on a saved or open network → `lounge-wifi connect <ssid>`.
- `accept` on a new secured network → password dialog with a `TextInput`
  (the air mouse has a keyboard). The field takes the keyboard focus; Enter
  connects, Esc cancels, and the launcher takes the focus back afterwards. The
  password goes to `lounge-wifi connect <ssid> --password-stdin` on stdin,
  never on a command line.
- `accept` on the connected network → "Forget …?" (Cancel default) →
  `lounge-wifi forget <ssid>`.
- Errors (wrong password, …) are shown as a toast with nmcli's message.
- The list refreshes every 10 s while the panel is open.
- NetworkManager allows these calls from the launcher's user service: the
  user is in `netdev` (checked with `nmcli general permissions` from
  `systemd-run --user`). From an SSH session scanning is not authorised.
- Volume is controlled by the TV, so there is no volume OSD.

### 8.3 settings.json

- Path: `~/.config/lounge/settings.json` (`$LOUNGE_SETTINGS` override).
- Read and written with Quickshell `FileView` (`setText`, `atomicWrites: true`,
  `watchChanges: true` — external edits over SSH apply live).
- A missing file means "all defaults". An unparsable file is logged as an
  error and treated as empty (never overwritten until the user changes a value).
- Shape (all keys optional; any key from `config.js` may be overridden,
  objects are deep-merged, arrays replaced):

```json
{
  "display": { "mode": "3840x2160@30", "scale": 2 },
  "files":   { "startDir": "/home/pi/Videos" },
  "browser": { "startUrl": "https://www.youtube.com" },
  "theme":   { "accent": "#4fc3f7", "fontScale": 1.0 },
  "dev":     { "fakeApps": false }
}
```

---

## 9. Configuration and theme

### 9.1 Layers

1. `shell/config.js` — defaults, deployed with the code.
2. `~/.config/lounge/settings.json` — user settings, **never overwritten by a
   deploy** (it lives outside the synced directory).
3. Environment (local dev only): `LOUNGE_DEV=1` forces `dev.fakeApps = true`
   and safe power commands; `LOUNGE_SETTINGS` relocates settings.json.

`Config.qml` exposes the merged result as properties (`apps`, `video`, `keys`,
`input`, `ui`, `theme`, `display`, `browser`, `power`, `dev`) that update live
when settings change.

### 9.2 `config.js` structure

```js
.pragma library

var apps = [
  { id: "browser", label: "Browser", icon: "globe", cmd: [/* chromium ... */], args: [] },
  { id: "files",   label: "Files",   icon: "folder", view: "files" }
  // a new tile is one entry: id, label, icon, cmd (+ args) or view
];
var files   = { startDir: "~/Videos", showHidden: false,
                mountRoots: ["/media/$USER", "/run/media/$USER"],
                types: [ { id: "video", label: "Video", icon: "film", extensions: [...], open: ["vlc", ...] },
                         { id: "audio", ... }, { id: "image", ... } ] };  // see §6.2
var browser = { uiScale: 2, startUrl: "", startPages: [ {label, url}, ... ] };  // "" = no start page: Chromium's own "On startup" setting (e.g. restore tabs) decides
var keys    = { up: ["Up"], down: ["Down"], left: ["Left"], right: ["Right"],
                accept: ["Return","Enter","Space","MouseLeft"], back: ["Escape","Backspace","Back","MouseRight"],
                pageUp: ["PageUp"], pageDown: ["PageDown"], home: ["HomePage"] };
var input   = { debounceMs: 300, closeGraceMs: 5000 };
var ui      = { clock: true, clock24h: true, background: "" };
var theme   = { accent: "#4fc3f7", accents: [...], fontScale: 1.0, ... };
var display = { mode: "3840x2160@30", scale: 2, confirmSeconds: 15, modes: [...], scales: [1,1.25,1.5,2] };
var power   = { reboot: ["systemctl","reboot"], poweroff: ["systemctl","poweroff"] };
var dev     = { fakeApps: false };
```

### 9.3 `Theme.qml`

One singleton: background, tile, tile-selected, accent, text, secondary text,
danger colors; UI and monospace font families; font sizes; corner radius;
spacing; tile and icon sizes. All dimensions are logical pixels derived from a
single unit `Theme.unit`, which follows the window height
(`unit = window.height / 135`, i.e. 8 px at 1080 logical px). Font sizes are
additionally multiplied by `theme.fontScale`.

### 9.4 What can be configured

- **Theme**: accent (presets + any hex in settings.json), font scale, base colors.
- **Applications**: tile list (e.g. YouTube as a second kiosk browser tile).
- **File browser**: start directory, file types and their programs, hidden files, mount roots.
- **Behaviour**: browser start page, keys, debounce, clock.
- **Background**: solid color or an image.

Icons: own SVG files in `shell/assets/icons/` (white strokes), referenced by
name (`globe`, `folder`, `settings`, `power`, `play`, `youtube`, `app`).

---

## 10. Scaling and 4K

- Output scale is set in the compositor:
  `wlr-randr --output <out> --mode 3840x2160@30Hz --scale 2`, performed by
  `lounge-apply-display` from `settings.json`.
- Default: scale 2, i.e. 1920×1080 logical. Quickshell, VLC and Chromium all get
  the scale from the compositor (fractional-scale / buffer-scale), so they
  render sharply at native 4K.
- Design in logical pixels: list font ≥ 28–32 px, large tiles, generous
  spacing, corner icons ≥ 48 px.
- 4K@60 vs 4K@30 vs 1080p depends on cable and TV; stored in one place
  (`settings.json`).
- Never assume a fixed resolution in QML: use the window size and `Theme.unit`.

---

## 11. Development and deployment pipeline (laptop → SSH → Pi)

### 11.1 Principles

- Code is written on the laptop. **Full acceptance testing happens on the Pi**,
  on the real TV, over SSH. A local mode (§12) covers fast iteration and
  automated tests without the Pi.
- Fast loop: save → `rsync` → Quickshell hot-reloads itself in under a second.
  Exception, found on the Pi: changes to `.js` files (`config.js`, `KeyMap.js`)
  are not hot-reloaded. Quickshell 0.3.2 does not watch imported `.js` files,
  and Qt caches compiled `.js` modules per process, so even a reload keeps the
  old code. `make sync` therefore restarts `lounge.service` when a `.js` file
  changed (this also stops a running app). `settings.json` stays live.
- `lounge-chromium` wraps Chromium: Home stops it with SIGTERM, which Chromium
  records as a crash (`profile.exit_type = "Crashed"`), and
  `--disable-session-crashed-bubble` no longer works. The wrapper marks the
  last exit as clean in `<user-data-dir>/Default/Preferences` before `exec`.
  Quickshell watches every file it loaded from the config directory
  (`Quickshell.watchFiles`, default `true`), including singletons and `qmldir`.
  **[VERIFY-PI]** that changes to `qmldir` are picked up; if not,
  `make restart`.
- The launcher runs as a **systemd --user** service (`lounge.service`): logs in
  `journalctl`, one-command restart, automatic restart after a crash.
- System configuration (labwc, service, helper scripts) is deployed by a
  separate command (`make system`) because it changes rarely.

### 11.2 Connection settings — `deploy/pi.env`

Git-ignored; template `deploy/pi.env.example`:

| Variable | Default | Meaning |
|---|---|---|
| `PI_HOST` | `lounge.local` | Hostname/IP of the Pi |
| `PI_USER` | `pi` | SSH user (also the autologin user) |
| `QS_CONFIG` | `lounge` | Quickshell config name |
| `WAYLAND_DISPLAY_NAME` | `wayland-0` | Wayland socket name in `/run/user/<uid>` |
| `EXPECTED_SCALE` | `2` | Scale checked by `make smoke` |
| `QS_REPO` | `https://git.outfoxxed.me/quickshell/quickshell.git` | Quickshell sources |
| `QS_REF` | `v0.3.2` | Tag or commit to build |
| `QS_CMAKE_OPTS` | *(empty)* | Extra CMake options, appended after the lean defaults (e.g. `-DUSE_JEMALLOC=OFF`) |
| `QS_JOBS` | `3` | Parallel build jobs (limit to avoid OOM) |

### 11.3 `deploy/scripts/lib.sh`

Loads `pi.env` (fails with a helpful message if missing), defines SSH options
with a shared connection (`ControlMaster=auto`,
`ControlPath=~/.ssh/lounge-%r@%h:%p`, `ControlPersist=10m`) and three functions:

- `pi_run <cmd>` — command on the Pi without a tty,
- `pi_tty <cmd>` — command with a tty (for `sudo` prompts),
- `pi_gui <cmd>` — command with access to the graphical session
  (`XDG_RUNTIME_DIR=/run/user/$(id -u)`, `WAYLAND_DISPLAY=$WAYLAND_DISPLAY_NAME`).

Plus helpers `ok`/`fail`/`info` for consistent output.

### 11.4 Make targets

The Makefile uses `.RECIPEPREFIX = >` (no tabs), `help` is the default goal and
lists targets from `## comments`.

| Target | Behaviour |
|---|---|
| `make setup` | One-time Pi setup over `pi_tty`: install packages (labwc, wlr-randr, vlc, chromium, grim, jq, rsync, libinput-tools, foot, qt6ct, pipewire, pipewire-pulse, wireplumber, pipewire-alsa, playerctl; `fontconfig` and `fonts-dejavu-core`, because Lite ships no fonts at all; git, cmake, ninja-build, pkg-config, ccache, spirv-tools, Qt6 base/declarative/wayland/svg/shadertools dev packages including the `-private-dev` variants, libwayland-dev, wayland-protocols, libcli11-dev, libjemalloc-dev, libdrm-dev) and the QML runtime modules (`qml6-module-qtquick`, `qml6-module-qt-labs-folderlistmodel`, …) plus `qt6-svg-plugins` for the SVG icons. All names verified with `apt-cache policy` on Trixie. Then `make system`, console autologin (`raspi-config nonint do_boot_behaviour B2`), and an idempotent append of the profile snippet to `~/.bash_profile` (marker comment). |
| `make build-qs` | Uploads `deploy/pi/build-quickshell.sh` and runs it with a tty: clone/fetch `QS_REPO` into `~/src/quickshell`, checkout `QS_REF`, `cmake -GNinja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_CXX_COMPILER_LAUNCHER=ccache -DDISTRIBUTOR="lounge-shell" $LEAN_OPTS $QS_CMAKE_OPTS`, where `LEAN_OPTS` disables the features the launcher does not use (crash handler, X11, i3, Hyprland, screencopy, PipeWire, PAM, polkit, greetd, UPower, tray, MPRIS, notifications, Bluetooth, network) and with them their build dependencies, `cmake --build -j$QS_JOBS`, `sudo cmake --install`, write the commit hash to `~/.lounge-quickshell.rev`. |
| `make sync` | `rsync -az --delete` of `shell/` to `~/.config/quickshell/$QS_CONFIG/` (excludes editor files, `.git`, `*.qmlc`). |
| `make watch` | Initial sync, then sync on every change in `shell/` (`inotifywait -r -m` on close_write, create, delete, move; ~150 ms debounce). A sync error is printed and does not stop the loop. |
| `make logs` | `journalctl --user -u lounge.service -f -n 100` on the Pi. |
| `make restart` | `systemctl --user restart lounge.service`, then prints `is-active`. |
| `make system` | Deploys `deploy/pi/*`: labwc files → `~/.config/labwc/`, service → `~/.config/systemd/user/`, `bin/*` → `~/.local/bin/` (mode 755), `daemon-reload`, then `labwc --reconfigure` (reloads `rc.xml`; falls back to SIGHUP). `autostart` changes require `make session`. |
| `make session` | Kills labwc; tty1 autologin starts a new session, so `autostart` runs again. |
| `make shot` | `grim` screenshot on the Pi (via `pi_gui`), copied with `scp` to `shot-<timestamp>.png`. |
| `make tour T=files` | Screenshot tour on the Pi: copies `tests/tours/lib.sh` and `tests/tours/<T>.sh`, which drive the launcher through the `dev` IPC target and take `grim` shots (apps included); fetches them to `.local/shots/pi/<T>-<time>/` and builds a labelled `report.png` (ImageMagick). The files tour keeps demo media in `/tmp/lounge-demo` on the Pi (a test video is generated with ffmpeg on the laptop when available). |
| `make smoke` | System health check (§13.2). |
| `make test` | Single-instance lock test over IPC on the Pi (§13.3). |
| `make stop-app` | Closes the running app: `ipc call app home`, then `ipc call app close` on the Pi. |
| `make keys` | `sudo libinput debug-events --show-keycodes` on the Pi (tty). |
| `make ssh` | Interactive shell on the Pi over the shared connection. |
| `make help` | Lists targets with descriptions. |

Local targets are listed in §12 and §13.

### 11.5 Files installed on the Pi

**`lounge.service`** (`~/.config/systemd/user/`):
`Type=simple`, `ExecStart=/usr/local/bin/quickshell -c lounge`,
`Environment=QT_QPA_PLATFORM=wayland`,
`Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin`,
`Restart=always`, `RestartSec=1`, `KillMode=control-group`,
`StartLimitIntervalSec=0` (in `[Unit]`). The service is not enabled for
automatic start (it needs the Wayland environment); labwc's `autostart` starts it.

**`labwc/autostart`**: `systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP`,
`dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP`,
`lounge-apply-display`, then `systemctl --user restart lounge.service`.

**`labwc/rc.xml`** **[VERIFY-PI]** against `man labwc-config` of the installed
version: no server-side decorations, zero gaps, focus does not follow the mouse,
keybinds `XF86HomePage` → `quickshell -c lounge ipc call app home`,
`A-Home` → `lounge-stop`, `A-F4` → `Close`; a window rule for all windows
(`identifier="*"`): `serverDecoration="no"` and action `Maximize`.

**`profile/bash_profile.snippet`**: on tty1 only, not over SSH, and only when no
Wayland session is running: `export PATH="$HOME/.local/bin:$PATH"; exec labwc`.

### 11.6 Daily workflow

1. `make watch` in one terminal, `make logs` in another.
2. Edit `shell/`, the result is visible on the TV immediately. QML errors go to
   the log (Quickshell also shows an on-screen error popup).
3. Test the remote on the real TV.
4. labwc/service/script changes: `make system` (+ `make session` for `autostart`).
5. Before a commit: `make check` locally, then `make smoke` and `make test` on the Pi.

### 11.7 Deployment rules

- Do not deploy QML while VLC is playing if you are testing state: hot reload
  creates a new launcher generation. State is adopted via `lounge-status`, but
  results can be confusing.
- Quickshell version is pinned with `QS_REF`; the actual commit is recorded on
  the Pi in `~/.lounge-quickshell.rev`.
- Rollback: `git checkout <commit>` on the laptop and `make sync`.
- `deploy/pi.env` is git-ignored (Pi address and user never land in the repo).

### 11.8 Troubleshooting

| Symptom | What to check |
|---|---|
| `make logs` shows nothing | User in group `systemd-journal`; was the service started (`systemctl --user status lounge`) |
| `ipc call` connection error | Is the launcher running; config name matches `-c lounge`; `XDG_RUNTIME_DIR` set |
| `grim`/`wlr-randr` cannot see the display | Socket name (`ls /run/user/1000`) vs `WAYLAND_DISPLAY_NAME` |
| Service does not start after reboot | labwc `autostart` must import `WAYLAND_DISPLAY` into systemd |
| Home does nothing | Key code (`make keys`), `rc.xml` syntax, fallback `Alt+Home` |
| Quickshell build OOM | Lower `QS_JOBS` |
| App starts and the launcher immediately returns | The app forked and exited (browser handing off to an existing process); check `--user-data-dir` |

---

## 12. Local development mode (laptop)

The dev laptop (Arch Linux, Quickshell 0.3.2, Wayland session) can run the
launcher directly from the repository. Nothing in local mode touches the Pi.

| Target | Behaviour |
|---|---|
| `make local` | Runs `quickshell -p shell` in a window with `LOUNGE_DEV=1`, `PATH=deploy/pi/bin:$PATH`, `LOUNGE_SETTINGS=.local/settings.json`, `LOUNGE_RUNTIME_DIR=.local/run`. Fake apps enabled, power commands disabled. Real VLC/Chromium launches work if installed. |
| `make local-headless` | Same, with `QT_QPA_PLATFORM=offscreen` (used by tests). |
| `make check` | All local tests: `bash -n` + `shellcheck` (if installed) on scripts, `qmllint` on QML, unit tests, IPC lock test and UI test against a headless instance. |

An IPC target `dev` drives the UI from scripts (UI tests locally, screenshot
tours on the Pi; the IPC socket is reachable only by the same user):

```
quickshell -p shell ipc call dev action <up|down|left|right|accept|back|pageUp|pageDown|home>
quickshell -p shell ipc call dev click <MouseLeft|MouseRight|...>
quickshell -p shell ipc call dev state        # → JSON: view, menu, files, settings, dialogs, app
quickshell -p shell ipc call dev browse <dir> # → opens the file browser at <dir>
quickshell -p shell ipc call dev shot <path>  # → grabs the window to a PNG
```

Fake apps and disabled power commands still need dev mode (`LOUNGE_DEV=1`).

`tests/run-headless.sh` copies `shell/` to a temporary directory (a unique
IPC identity, so a `make local` window does not interfere), creates a fixture
media tree and a fixture `settings.json` (fake video player `sh -c "sleep N"`,
an image type without a program, fake
browser `sleep 60`, 3 s display confirmation), starts the instance offscreen,
runs the given test and fails if the launcher log contains QML errors.
`tests/ui-local.sh` saves screenshots to `.local/shots/`.

This allows automated, scripted UI navigation and screenshots without a
display server.

---

## 13. Testing

### 13.1 Levels

| Level | Where | What |
|---|---|---|
| Static | laptop | `bash -n`, `shellcheck` (optional), `qmllint` (warnings are reviewed; unresolved Quickshell types are tolerated) |
| Unit (scripts) | laptop | `tests/unit-bin.sh`: `lounge-run` lock/exit codes/PID file/signal forwarding, `--detach`, `lounge-wait`, `lounge-stop` (TERM and KILL escalation), `lounge-status` (stale PID cleanup), `lounge-apply-display` settings parsing and `--list` parsing (with a fake `wlr-randr` on `PATH`) |
| IPC lock | laptop (headless) and Pi | `tests/ipc-lock.sh` (§13.3) |
| UI | laptop (headless) | `tests/ui-local.sh`: navigate menu → files → directories → back; position memory; fake app launch and return; power dialog default Cancel; settings pickers; screenshots saved to `.local/shots/` |
| Smoke | Pi | `make smoke` (§13.2) |
| Manual acceptance | Pi + TV | §14 |

### 13.2 `make smoke` (exit 0 = success; each check prints `ok` or `FAIL`)

- SSH connection,
- labwc process running,
- Wayland socket present in `/run/user/<uid>/`,
- `lounge.service` active,
- `quickshell` process running,
- no `ERROR` lines in the service log during the last 2 minutes,
- output scale equals `EXPECTED_SCALE` (`wlr-randr`),
- a screenshot can be taken (`grim` to `/tmp`).

### 13.3 `make test` / `tests/ipc-lock.sh`

Requires the `app` IPC target and fake apps. On the Pi the test temporarily sets
`dev.fakeApps = true` in `settings.json` (with `jq`, original restored on exit,
live-reloaded through `FileView.watchChanges`). Steps:

1. `home`, wait → `status` is `idle`,
2. `launch fake 30` → `true`,
3. second `launch fake 30` → `false`,
4. `status` → `running:fake`,
5. `lounge-run x sleep 1` directly → exit code 99 (lock held outside the launcher),
6. `home`, wait up to 5 s → `status` is `idle`.

---

## 14. Acceptance criteria

1. After the Pi boots, without keyboard or login, the main menu fills the 4K
   screen and is readable from the couch.
2. All navigation works with arrows, Enter and Back on the air mouse; the
   pointer works as an extra.
3. The menu has two large application tiles and small Settings and Power icons
   in the corner, reachable with `up`.
4. File browser: entering a sub-directory and going back with Back (parent
   folders) all the way to `/` and then the menu; selection is remembered.
5. Enter on a video file starts VLC fullscreen; after the film ends or VLC is
   closed the launcher shows the same directory and selection.
6. **Home hides VLC or the browser (media paused) and returns to the launcher**;
   the tile brings it back, Close on the menu ends it; Back in the
   browser goes back a page. Home with no app returns to the menu from any view.
7. While an app runs it is impossible to start a second app or a second instance
   (including rapid repeated Enter and after a launcher reload).
8. The Power icon opens a confirmation with "Cancel" selected; "Power off" shuts
   the system down.
9. Settings: changing scale or mode asks for confirmation within 15 s and
   reverts automatically; settings survive a reboot.
10. Changing the accent color or adding a tile in `config.js` is visible without
    touching QML.
11. A Quickshell crash is followed by an automatic restart within a few seconds
    (systemd).
12. The UI is sharp and consistently sized between the launcher and the apps.
13. Pipeline: `make watch` deploys a QML change in under 2 s and it is visible on
    the TV without a restart; `make smoke` and `make test` pass.
14. Local: `make check` passes on the dev laptop.

---

## 15. Verified APIs and resolved decisions

Verified against the installed Quickshell 0.3.2 `.qmltypes` and by running a
headless instance locally:

| Item | Result |
|---|---|
| `FloatingWindow` | Available (`Quickshell` module); has `title`, `maximized`, `fullscreen`, `color` |
| `IpcHandler` | `target`, `enabled`; functions with typed args (`string`, `int`, `bool`) and return types; CLI `quickshell -p/-c … ipc call <target> <fn> <args…>` prints the return value (`true`/`false`) |
| `Process` | `command` (string list), `running`, `environment`, `stdout: StdioCollector/SplitParser`, signal `exited(exitCode, exitStatus)`, `startDetached()` |
| `FileView` | `path`, `text()`, `setText()`, `atomicWrites`, `watchChanges`, `printErrors`, signals `loaded`, `loadFailed`, `fileChanged`, `saved`, `saveFailed` |
| `Quickshell` global | `env(name)`, `shellDir`, `watchFiles`, `execDetached()`, `reloadCompleted` |
| `SystemClock` | `precision`, `date`, `hours`, `minutes` |
| `PersistentProperties` | Available; used to keep view/dir/positions across hot reloads |
| `Qt.labs.folderlistmodel` | Present in Qt 6, but unreliable for this use (§6.1); not used |
| Headless run | `QT_QPA_PLATFORM=offscreen` works with IPC; `grabToImage` works for screenshots |
| Singletons | Files with `pragma Singleton` in the config directory are registered automatically; sub-directories are imported as `qs.<dir>` (`import qs`, `import qs.components`). No hand-written `qmldir` is needed |
| Hot reload | Touching a loaded file reloads the config; a detached app survives and is adopted (covered by `tests/ui-local.sh`) |

Decisions:

- Browser: Chromium (Firefox only via config).
- Quickshell pinned to `v0.3.2` on the Pi (same as the dev laptop).
- Apps are launched detached + `lounge-wait` (§3.1) instead of a long-lived
  `Process`, so hot reload never kills the running app.
- UI language: English.
- Local dev mode and headless UI tests added (not in the original draft).

---

## 16. Work plan

0. **Spec** (this document).
1. **Pipeline**: Makefile, `deploy/scripts`, `deploy/pi` files, `pi.env.example`.
2. **Helper scripts** + unit tests.
3. **Launcher skeleton**: `shell.qml`, `Config`, `Settings`, `Theme`, `KeyMap`,
   `MainMenu` (tiles, corner icons, focus zones).
4. **FileBrowser**: listing, file types, position memory, USB roots, pick mode.
5. **AppRunner**: launch/adopt/wait/stop, IPC, fake apps; IPC lock test.
6. **PowerDialog, SettingsView, ConfirmDisplayDialog**.
7. **Polish**: debounce, pointer, error toasts, README.
8. **Local test suite** (`make check`), then — by the user — first full run on the
   Pi: `make setup`, `make build-qs`, `make system`, reboot, `make smoke`,
   `make test`, acceptance list (§14), resolving every **[VERIFY-PI]**.

---

## 17. Risks and open questions

| Risk | Check / mitigation |
|---|---|
| Qt too old on Pi OS | Use Trixie; last resort Ubuntu 24.04+/Fedora for Pi |
| `FloatingWindow` not maximized by labwc | Window rule `Maximize`; fallback `fullscreen: true` in `shell.qml` (config `ui.fullscreen`) |
| Hot reload not picking up `qmldir` | `make restart` (service is back in ~1 s) |
| Browser hands off to an existing process | Dedicated `--user-data-dir`; Pi OS `chromium` wrapper must `exec` |
| Focus not returning to the launcher after the app exits | labwc focuses the next window; additionally `forceActiveFocus()` on `finished` |
| `rc.xml` syntax differs between labwc versions | `man labwc-config`, test with `make system` |
| 4K@60 performance on Pi 5 | Try 4K@30 or 1080p; VLC with HW HEVC decoding |
| Air mouse sends different key codes | `config.js` → `keys`, read codes with `make keys`, remap with `keyd` |
| `poweroff`/`reboot` permissions | logind usually allows the active session; otherwise a polkit rule |
| `wlr-randr` mode format / JSON support | Script accepts both; `--json` with text fallback |
| Quickshell package on laptop built against an older Qt | Arch warns on mismatch; rebuild the package if crashes appear (local only) |
