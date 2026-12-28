//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components
import "KeyMap.js" as KeyMap

// Lounge Shell entry point: one full-screen window, view switching, a single
// key dispatch point, global overlays (running app, toasts) and the dev IPC.
ShellRoot {
    id: shellRoot

    FloatingWindow {
        id: win

        title: "Lounge Shell"
        visible: true
        color: Theme.background
        implicitWidth: 1920
        implicitHeight: 1080
        maximized: true
        fullscreen: Config.ui.fullscreen === true

        onHeightChanged: Theme.windowHeight = height
        Component.onCompleted: Theme.windowHeight = height

        Item {
            id: root
            anchors.fill: parent
            focus: true

            PersistentProperties {
                id: st
                reloadableId: "shellState"
                property string view: "menu"   // menu | files | settings
            }

            function showView(v) {
                st.view = v;
                if (v === "files")
                    files.open();
                else if (v === "settings")
                    settings.open();
                root.forceActiveFocus();
            }

            function goHome() {
                if (power.visible)
                    power.choose(0);
                settings.cancelAll();
                st.view = "menu";
                root.forceActiveFocus();
            }

            function activeView() {
                return st.view === "files" ? files : st.view === "settings" ? settings : menu;
            }

            // Returns true when the action was consumed.
            function dispatch(a) {
                if (KeyMap.actions.indexOf(a) < 0)
                    return false;
                if (a === "home") {
                    AppRunner.home();
                    return true;
                }
                // While an app is on screen (or starts), the launcher stays passive.
                if (AppRunner.foreground)
                    return true;
                if (a === "accept" && Date.now() - AppRunner.lastFinishedAt < (Config.input.debounceMs || 0))
                    return true;
                if (power.visible)
                    return power.handleAction(a);
                return activeView().handleAction(a);
            }

            Keys.onPressed: event => {
                const a = KeyMap.actionFor(Qt, Config.keys, event.key, event.modifiers);
                if (a !== "")
                    event.accepted = root.dispatch(a);
            }

            // Solid background (also makes dev screenshots match the screen).
            Rectangle {
                anchors.fill: parent
                color: Theme.background
            }

            // Mouse buttons -> actions (Config.keys, e.g. MouseLeft = accept).
            // Sits below the views: their MouseAreas only track hover
            // (hover moves the highlight), so every click lands here and acts
            // on the highlighted item, like the matching key would.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: mouse => root.pressButton(mouse.button)
            }

            function pressButton(button) {
                const a = KeyMap.actionForButton(Qt, Config.keys, button);
                return a !== "" && root.dispatch(a);
            }

            // Optional background image.
            Image {
                anchors.fill: parent
                visible: source !== ""
                source: Config.ui.background ? "file://" + Config.ui.background : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            MainMenu {
                id: menu
                anchors.fill: parent
                visible: st.view === "menu"
                onOpenView: v => root.showView(v)
                onLaunchApp: id => AppRunner.launchById(id, "")
                onOpenSettings: root.showView("settings")
                onOpenPower: power.open()
            }

            FileBrowser {
                id: files
                anchors.fill: parent
                visible: st.view === "files"
                onExitRequested: root.showView("menu")
            }

            SettingsView {
                id: settings
                anchors.fill: parent
                visible: st.view === "settings"
                onExitRequested: root.showView("menu")
                onMessage: text => toast.show(text)
                onFocusReleased: root.forceActiveFocus()
            }

            PowerDialog {
                id: power
            }

            // Shown while an app is starting/running (normally covered by its window).
            Rectangle {
                id: runningOverlay
                anchors.fill: parent
                visible: AppRunner.foreground
                color: Theme.background
                z: 50

                MouseArea { anchors.fill: parent; hoverEnabled: true }

                Column {
                    anchors.centerIn: parent
                    spacing: Theme.spacing
                    Logo {
                        anchors.horizontalCenter: parent.horizontalCenter
                        size: Theme.unit * 24
                    }
                    Item { width: 1; height: Theme.unit }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (AppRunner.phase === "starting" ? "Starting " : "Running: ") + AppRunner.labelFor(AppRunner.currentApp)
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontLarge
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Home: back to the menu"
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                    }
                }
            }

            // Toast at the bottom for short messages and errors.
            Rectangle {
                id: toast
                property string text: ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.margin * 2
                width: Math.min(parent.width - 2 * Theme.margin, toastText.implicitWidth + 2 * Theme.spacing)
                height: toastText.implicitHeight + Theme.spacing
                radius: Theme.radius
                color: Theme.surfaceHigh
                border.width: Math.max(1, Theme.border / 2)
                border.color: Theme.accent
                opacity: 0
                visible: opacity > 0
                z: 200

                function show(t) {
                    text = t;
                    opacity = 1;
                    toastTimer.restart();
                }

                Behavior on opacity { NumberAnimation { duration: 200 } }
                Timer { id: toastTimer; interval: 4000; onTriggered: toast.opacity = 0 }

                Text {
                    id: toastText
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, toast.parent.width - 4 * Theme.margin)
                    text: toast.text
                    color: Theme.text
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                }
            }

            Connections {
                target: AppRunner
                function onGoHome() {
                    root.goHome();
                }
                function onFinished(appId, code) {
                    root.forceActiveFocus();
                }
                function onClosing(appId) {
                    toast.show("Closing " + AppRunner.labelFor(appId) + "…");
                }
                // Hidden: the launcher is on screen again and takes the keys.
                function onPhaseChanged() {
                    if (AppRunner.phase === "hidden")
                        root.forceActiveFocus();
                }
                function onFailed(appId, reason) {
                    const app = AppRunner.findApp(appId);
                    toast.show("Could not start " + (app && app.label ? app.label : appId) + ": " + reason);
                    root.forceActiveFocus();
                }
            }

            Component.onCompleted: {
                if (st.view === "files")
                    files.open();
                forceActiveFocus();
            }
        }
    }

    // Display mode and scale are applied once per session (labwc autostart).
    // A TV that is switched off disappears as an output; when it comes back,
    // labwc enables it with its preferred mode (e.g. 4K@60, which the TV may
    // not show through the cable) and scale 1. Re-apply settings.json then.
    QtObject {
        id: outputWatch
        property var known: []

        function names() {
            // Qt's placeholder screen (no outputs at all) has no name.
            return Quickshell.screens.map(s => s.name).filter(n => n !== "");
        }
        function check() {
            const now = names();
            const added = now.filter(n => known.indexOf(n) < 0);
            known = now;
            if (added.length > 0) {
                console.info("lounge: output " + added.join(", ") + " appeared: re-applying display settings");
                reapplyTimer.restart();
            }
        }
        Component.onCompleted: known = names()
    }

    Connections {
        target: Quickshell
        function onScreensChanged() { outputWatch.check(); }
    }

    Timer {
        id: reapplyTimer
        interval: 1500           // let labwc finish configuring the new output
        onTriggered: reapplyProc.running = true
    }

    Process {
        id: reapplyProc
        command: ["lounge-apply-display"]
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("lounge: re-apply display: " + text.trim())
        }
    }

    // No "Quickshell reloaded" popup on the TV.
    Connections {
        target: Quickshell
        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup();
        }
        function onReloadFailed(error) {
            Quickshell.inhibitReloadPopup();
        }
    }

    // Scripted remote control: UI tests, and screenshots of the Pi from the
    // laptop (same-user IPC socket only).
    IpcHandler {
        target: "dev"

        function action(name: string): string {
            return root.dispatch(name) ? "ok" : "ignored";
        }
        function click(button: string): string {
            const b = KeyMap.buttons[button];
            if (b === undefined)
                return "unknown";
            return root.pressButton(Qt[b]) ? "ok" : "ignored";
        }
        function state(): string {
            return JSON.stringify({
                view: st.view,
                app: AppRunner.currentApp,
                phase: AppRunner.phase,
                windows: AppRunner.appWindows().map(w => ({ appId: w.appId, minimized: w.minimized })),
                power: power.visible,
                powerIndex: power.buttonIndex,
                powerLast: power.lastAction,
                toast: toast.opacity > 0 ? toast.text : "",
                accent: String(Theme.accent),
                fontScale: Theme.fontScale,
                menu: menu.stateInfo(),
                files: files.stateInfo(),
                settings: settings.stateInfo()
            });
        }
        // Types text into the focused text field (Wi-Fi password).
        function type(text: string): string {
            return settings.typeText(text) ? "ok" : "ignored";
        }
        // Opens the file browser at `path` (scripted tours start from a known folder).
        function browse(path: string): string {
            if (AppRunner.foreground)
                return "busy";
            root.showView("files");
            files.setDir(path);
            return "ok";
        }
        function shot(path: string): bool {
            return root.grabToImage(result => result.saveToFile(path));
        }
    }
}
