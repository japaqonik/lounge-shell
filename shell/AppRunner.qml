pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Runs one external application at a time through the lounge-* helpers.
//
//   idle ──launch──► starting ──lounge-run ok──► running ◄──restore── hidden
//                                                   │ Home (pause + minimize) ▲
//                                                   └─────────────────────────┘
//   hidden ──close (Close button, or launching another app)──► closing ──► idle
//   any state ──lounge-wait returns (the app exited)──► idle
//
// Home does not close the app: it pauses media players (lounge-pause, MPRIS)
// and minimizes the app's windows, so the launcher shows. Launching the same
// app again (no file argument) restores it at once; launching a different one
// closes the hidden app first and starts the new one when it has exited.
//
// Apps are started detached (lounge-run --detach) so a hot reload or launcher
// crash never kills them; a new generation adopts the state via lounge-status.
//
// Closing first asks the app's windows to close (like their close button), so
// the app shuts down normally and saves its state: Chromium treats SIGTERM as a
// session end and loses cookies and settings. If the app is still running after
// input.closeGraceMs, or close() is called again, lounge-stop sends SIGTERM/SIGKILL.
Singleton {
    id: root

    property string currentApp: ""
    property string phase: "idle"          // idle | starting | running | hidden | closing
    // An app process exists (in any phase but idle).
    readonly property bool busy: currentApp !== ""
    // The app is (about to be) on screen: the launcher stays passive.
    readonly property bool foreground: phase === "starting" || phase === "running"
    // The app runs behind the launcher (hidden, or closing from there).
    readonly property bool background: phase === "hidden" || phase === "closing"
    property var _pending: null            // { appId, argv } launched once the hidden app has exited
    property real lastFinishedAt: 0
    property bool _stopRequested: false
    // Binding the toplevel list at startup: Quickshell connects to the
    // compositor's window list lazily, on first use, and an empty list at Home
    // time would skip the graceful close.
    readonly property int windowCount: ToplevelManager.toplevels ? ToplevelManager.toplevels.values.length : 0

    signal finished(string appId, int exitCode)
    signal failed(string appId, string reason)
    signal goHome()
    signal closing(string appId)           // a hidden app is being closed for another one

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

    // Display name of an app id: the tile label, or the file type ("video").
    function labelFor(appId) {
        const app = findApp(appId);
        if (app)
            return app.label || appId;
        const type = Config.fileTypeById(appId);
        return type ? (type.label || appId).toLowerCase() : appId;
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

    // Opens a file with the program configured for its type (always a new start).
    function openFile(path) {
        if (foreground)
            return false;
        const type = Config.fileType(path.substring(path.lastIndexOf("/") + 1));
        const argv = fileArgv(type, path);
        return argv ? _launchOrSwitch(type.id, argv) : false;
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
        if (foreground)
            return false;
        const a = (arg === undefined || arg === null) ? "" : String(arg);
        // The hidden app itself: bring it back as it was.
        if (phase === "hidden" && appId === currentApp && a === "") {
            restore();
            return true;
        }
        const argv = argvFor(appId, a);
        if (!argv) {
            failed(appId, "Unknown application");
            return false;
        }
        return _launchOrSwitch(appId, argv);
    }

    // Starts argv now, or after closing the app running in the background.
    function _launchOrSwitch(appId, argv) {
        if (!busy)
            return launch(appId, argv);
        _pending = { appId: appId, argv: argv };
        if (phase === "hidden") {
            closing(currentApp);
            close();
        }
        return true;
    }

    // Home: hide the running app (Home while it starts cancels the start), or
    // ask the launcher to show the main menu.
    function home() {
        if (phase === "running")
            hide();
        else if (phase === "starting")
            _stopRequested = true;
        else
            goHome();
    }

    // Pauses media and minimizes the app's windows; the launcher keeps its view.
    function hide() {
        if (phase !== "running")
            return;
        pauser.running = true;
        const wins = appWindows();
        console.info("lounge: home: hiding " + currentApp + " (" + wins.length + " window(s))");
        for (const w of wins)
            w.minimized = true;
        phase = "hidden";
    }

    // Brings the hidden app back on screen.
    function restore() {
        if (phase !== "hidden")
            return;
        const wins = appWindows();
        console.info("lounge: restoring " + currentApp + " (" + wins.length + " window(s))");
        for (const w of wins) {
            w.minimized = false;
            w.activate();
        }
        phase = "running";
    }

    // Closes the hidden app; called again while it closes, it does not wait.
    function close() {
        if (phase === "closing")
            stopper.running = true;
        else if (phase === "hidden")
            _stop();
    }

    // Windows of the running app: every toplevel except the launcher itself.
    function appWindows() {
        const all = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        return all.filter(t => t && t.title !== "Lounge Shell" && t.appId !== "org.quickshell");
    }

    function _stop() {
        phase = "closing";
        const wins = appWindows();
        const all = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : [];
        console.info("lounge: closing " + wins.length + " window(s) of " + all.length + ": "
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
        const next = _pending;
        _pending = null;
        if (next)
            launch(next.appId, next.argv);
    }

    function _adopt(appId) {
        currentApp = appId;
        phase = "running";
        waiter.running = true;
        adoptCheck.restart();
    }

    // After a launcher restart: an app whose windows are all minimized was hidden.
    Timer {
        id: adoptCheck
        interval: 700
        onTriggered: {
            const wins = root.appWindows();
            if (root.phase === "running" && wins.length > 0 && wins.every(w => w.minimized))
                root.phase = "hidden";
        }
    }

    Process {
        id: pauser
        command: ["lounge-pause"]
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
        onTriggered: if (root.phase === "closing") stopper.running = true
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
        // Closes the app in the background (the Close button on the menu).
        function close(): void {
            root.close();
        }
        function status(): string {
            // running:<id> (also while starting), hidden:<id>, closing:<id> or idle.
            return !root.busy ? "idle" : (root.background ? root.phase : "running") + ":" + root.currentApp;
        }
        function launch(appId: string, arg: string): bool {
            return root.launchById(appId, arg);
        }
        function open(path: string): bool {
            return root.openFile(path);
        }
    }
}
