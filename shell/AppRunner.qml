pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Runs one external application at a time through the lounge-* helpers.
//
//   idle ──launch──► starting ──lounge-run ok──► running ──lounge-wait returns──► idle
//
// Apps are started detached (lounge-run --detach) so a hot reload or launcher
// crash never kills them; a new generation adopts the state via lounge-status.
//
// Home first asks the app's windows to close (like their close button), so the
// app shuts down normally and saves its state: Chromium treats SIGTERM as a
// session end and loses cookies and settings. If the app is still running after
// input.closeGraceMs, or Home is pressed again, lounge-stop sends SIGTERM/SIGKILL.
Singleton {
    id: root

    property string currentApp: ""
    property string phase: "idle"          // idle | starting | running
    readonly property bool busy: currentApp !== ""
    property real lastFinishedAt: 0
    property bool _stopRequested: false
    // Binding the toplevel list at startup: Quickshell connects to the
    // compositor's window list lazily, on first use, and an empty list at Home
    // time would skip the graceful close.
    readonly property int windowCount: ToplevelManager.toplevels ? ToplevelManager.toplevels.values.length : 0

    signal finished(string appId, int exitCode)
    signal failed(string appId, string reason)
    signal goHome()

    function findApp(appId) {
        const apps = Config.apps || [];
        for (let i = 0; i < apps.length; i++)
            if (apps[i].id === appId)
                return apps[i];
        // The console has no tile; it is started from Settings.
        if (appId === "terminal" && Config.terminal && Config.terminal.cmd)
            return { id: "terminal", label: Config.terminal.label || "Console", cmd: Config.terminal.cmd };
        return null;
    }

    // Builds the argument vector for an app id; null when unknown.
    function argvFor(appId, arg) {
        const a = (arg === undefined || arg === null) ? "" : String(arg);
        if (appId === "fake")
            return Config.dev.fakeApps ? ["sleep", a !== "" ? a : "30"] : null;
        const app = findApp(appId);
        if (!app) {
            const type = Config.fileTypeById(appId);
            return type && a !== "" ? fileArgv(type, a) : null;
        }
        if (!app || !app.cmd || app.cmd.length === 0)
            return null;
        let extra;
        if (a !== "")
            extra = [a];
        else if (app.args && app.args.length > 0)
            extra = app.args;
        else if (app.useStartUrl && Config.browser.startUrl)
            extra = [Config.browser.startUrl];
        else
            extra = [];
        const uiScale = String(Number(Config.browser.uiScale) || 1);
        return expandArgs(app.cmd.concat(extra)).map(s => s.replace("{uiScale}", uiScale));
    }

    // Replaces {appScale} with ui.appScale and {appScale*N} with N times it
    // (rounded): the scale of VLC, the console, ... relative to the display.
    function expandArgs(list) {
        const scale = Number(Config.ui.appScale) || 1;
        return list.map(s => String(s).replace(/\{appScale(?:\*(\d+(?:\.\d+)?))?\}/g,
            (m, n) => n ? String(Math.round(scale * Number(n))) : String(scale)));
    }

    // Command for opening `path` with a file type's "open" command; null when
    // the type has no command. "{file}" is replaced, otherwise the path is appended.
    function fileArgv(type, path) {
        const cmd = (type && type.open) || [];
        if (cmd.length === 0)
            return null;
        if (cmd.some(s => String(s).indexOf("{file}") >= 0))
            return expandArgs(cmd).map(s => s.split("{file}").join(path));
        return expandArgs(cmd).concat([path]);
    }

    // Opens a file with the program configured for its type.
    function openFile(path) {
        if (busy)
            return false;
        const type = Config.fileType(path.substring(path.lastIndexOf("/") + 1));
        const argv = fileArgv(type, path);
        return argv ? launch(type.id, argv) : false;
    }

    function launch(appId, argv) {
        if (busy || !argv || argv.length === 0)
            return false;
        currentApp = appId;
        phase = "starting";
        _stopRequested = false;
        starter.command = ["lounge-run", "--detach", appId].concat(argv);
        starter.running = true;
        return true;
    }

    function launchById(appId, arg) {
        if (busy)
            return false;
        const argv = argvFor(appId, arg);
        if (!argv) {
            failed(appId, "Unknown application");
            return false;
        }
        return launch(appId, argv);
    }

    // Home: stop the running app, or ask the launcher to show the main menu.
    function home() {
        if (!busy) {
            goHome();
        } else if (phase === "starting") {
            _stopRequested = true;
        } else if (closeTimer.running) {
            stopper.running = true;          // second Home: do not wait
        } else {
            _stop();
        }
    }

    // Windows of the running app: every toplevel except the launcher itself.
    function appWindows() {
        const all = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        return all.filter(t => t && t.title !== "Lounge Shell" && t.appId !== "org.quickshell");
    }

    function _stop() {
        const wins = appWindows();
        const all = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        console.info("lounge: home: closing " + wins.length + " window(s) of " + all.length + ": "
                     + all.map(t => t.appId + "/" + t.title).join(", "));
        if (wins.length === 0) {
            stopper.running = true;
            return;
        }
        for (const w of wins)
            w.close();
        closeTimer.restart();
    }

    function _finish(code) {
        closeTimer.stop();
        const app = currentApp;
        currentApp = "";
        phase = "idle";
        lastFinishedAt = Date.now();
        if (app !== "")
            finished(app, code);
    }

    function _adopt(appId) {
        currentApp = appId;
        phase = "running";
        waiter.running = true;
    }

    Process {
        id: starter
        stderr: StdioCollector { id: starterErr }
        onExited: code => {
            if (code === 0) {
                root.phase = "running";
                waiter.running = true;
                if (root._stopRequested)
                    root._stop();
            } else if (code === 99) {
                // Someone else holds the lock (e.g. started before a restart).
                root.currentApp = "";
                root.phase = "idle";
                statusProc.running = true;
            } else {
                const app = root.currentApp;
                root.currentApp = "";
                root.phase = "idle";
                root.lastFinishedAt = Date.now();
                const reason = code === 127 ? "Command not found" : ("Exited with code " + code);
                console.warn("lounge: " + app + " failed to start: " + reason + " " + starterErr.text.trim());
                root.failed(app, reason);
            }
        }
    }

    Process {
        id: waiter
        command: ["lounge-wait"]
        onExited: root._finish(0)
    }

    Process {
        id: stopper
        command: ["lounge-stop"]
    }

    Timer {
        id: closeTimer
        interval: Config.input.closeGraceMs || 5000
        onTriggered: if (root.busy) stopper.running = true
    }

    Process {
        id: statusProc
        command: ["lounge-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = text.trim();
                if (s.startsWith("running:") && !root.busy)
                    root._adopt(s.substring(8));
            }
        }
    }

    Component.onCompleted: statusProc.running = true

    IpcHandler {
        target: "app"

        function home(): void {
            root.home();
        }
        function status(): string {
            return root.busy ? "running:" + root.currentApp : "idle";
        }
        function launch(appId: string, arg: string): bool {
            return root.launchById(appId, arg);
        }
        function open(path: string): bool {
            return root.openFile(path);
        }
    }
}
