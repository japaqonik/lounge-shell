import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components

// Settings list. Enter opens a value picker; Enter in the picker applies,
// Back cancels. Display changes are applied first and confirmed afterwards.
Item {
    id: root

    property int index: 0
    property string picker: ""           // "" or the id of the open picker
    property int pickerIndex: 0
    property var pickerOptions: []
    property var availableModes: []
    property var info: ({})
    property var installedApps: []       // lounge-apps list
    property var sound: ({})             // lounge-sound status
    property string version: (versionFile.text() || "").trim()

    // Pending display change (applied, waiting for confirmation).
    property var pendingDisplay: null

    signal exitRequested()
    signal message(string text)
    // A text field had the keyboard focus; the launcher takes it back.
    signal focusReleased()

    readonly property var items: [
        { id: "wifi", label: "Wi-Fi", value: wifiPanel.summary },
        { id: "sound", label: "Sound", value: soundLabel() },
        { id: "mode", label: "Display mode", value: String(Config.display.mode) },
        { id: "scale", label: "Display scale", value: String(Config.display.scale) + "×" },
        { id: "startDir", label: "Start directory", value: prettyPath(Config.files.startDir) },
        { id: "startUrl", label: "Browser start page", value: startPageLabel(Config.browser.startUrl) },
        { id: "accent", label: "Accent color", value: accentLabel(Config.theme.accent), swatch: String(Config.theme.accent) },
        { id: "fontScale", label: "Font size", value: fontLabel(Config.theme.fontScale) },
        { id: "tiles", label: "Tiles", value: Config.tiles.length > 0 ? Config.tiles.length + " added" : "None added" },
        { id: "console", label: Config.terminal.label || "Console", value: "" },
        { id: "about", label: "About", value: "" }
    ]

    // ---- labels ----------------------------------------------------------
    function soundLabel() {
        if (sound.available === undefined)
            return "…";
        if (!sound.available)
            return "PipeWire not installed";
        return sound.default ? sound.default.description : "No output (TV off?)";
    }
    function prettyPath(p) {
        return p && p.startsWith(Config.home) ? "~" + p.substring(Config.home.length) : (p || "");
    }
    function startPageLabel(url) {
        const p = (Config.browser.startPages || []).find(x => x.url === url);
        return p ? p.label : (url || "None");
    }
    function accentLabel(c) {
        const a = (Config.theme.accents || []).find(x => String(x.color).toLowerCase() === String(c).toLowerCase());
        return a ? a.label : String(c);
    }
    function fontLabel(v) {
        const f = (Config.theme.fontScales || []).find(x => Number(x.value) === Number(v));
        return f ? f.label : String(v);
    }

    // ---- lifecycle -------------------------------------------------------
    function open() {
        picker = "";
        modesProc.running = true;
        wifiPanel.refreshStatus();
        appsProc.running = true;
        soundStatusProc.running = true;
    }

    // Called on Home / leaving: close pickers, revert an unconfirmed display change.
    function cancelAll() {
        if (confirmDialog.visible)
            confirmDialog.close(false);
        if (wifiPanel.visible)
            wifiPanel.close();
        picker = "";
    }

    // For scripted tests (dev IPC): types into the focused text field.
    function typeText(t) {
        return picker === "wifi" && wifiPanel.typeText(t);
    }

    // ---- pickers ---------------------------------------------------------
    function openPicker(id) {
        let opts = [];
        let cur = 0;
        switch (id) {
        case "mode": {
            const modes = availableModes.length > 0 ? availableModes : (Config.display.modes || []);
            opts = modes.map(m => ({ label: m.replace("@", "  @ ") + " Hz", value: m }));
            cur = modes.indexOf(String(Config.display.mode));
            break;
        }
        case "scale":
            opts = (Config.display.scales || []).map(s => ({ label: s + "×", value: s }));
            cur = (Config.display.scales || []).findIndex(s => Number(s) === Number(Config.display.scale));
            break;
        case "startUrl":
            opts = (Config.browser.startPages || []).map(p => ({ label: p.label, sub: p.url, value: p.url }));
            cur = opts.findIndex(o => o.value === Config.browser.startUrl);
            break;
        case "accent":
            opts = (Config.theme.accents || []).map(a => ({ label: a.label, value: a.color, swatch: a.color }));
            cur = opts.findIndex(o => String(o.value).toLowerCase() === String(Config.theme.accent).toLowerCase());
            break;
        case "fontScale":
            opts = (Config.theme.fontScales || []).map(f => ({ label: f.label, value: f.value }));
            cur = opts.findIndex(o => Number(o.value) === Number(Config.theme.fontScale));
            break;
        case "startDir":
            dirPicker.start(Config.files.startDir);
            break;
        case "wifi":
            wifiPanel.open();
            break;
        case "sound":
            opts = soundOptions();
            soundStatusProc.running = true;
            break;
        case "tiles":
            opts = tileOptions();
            appsProc.running = true;         // refresh: a web app may have just been installed
            break;
        case "console":
            AppRunner.launchById("terminal", "");
            return;
        case "about":
            infoProc.running = true;
            break;
        }
        pickerOptions = opts;
        pickerIndex = Math.max(0, cur);
        picker = id;
    }

    function applyPicker() {
        const opt = pickerOptions[pickerIndex];
        const id = picker;
        picker = "";
        if (!opt)
            return;
        switch (id) {
        case "mode":
            changeDisplay(String(opt.value), Config.display.scale);
            break;
        case "scale":
            changeDisplay(String(Config.display.mode), opt.value);
            break;
        case "startUrl":
            Settings.set("browser.startUrl", opt.value);
            break;
        case "accent":
            Settings.set("theme.accent", opt.value);
            break;
        case "fontScale":
            Settings.set("theme.fontScale", opt.value);
            break;
        case "tiles":
            applyTile(String(opt.value));
            break;
        case "sound":
            applySound(String(opt.value));
            break;
        }
    }

    // ---- sound -----------------------------------------------------------
    // Test sound first, then the outputs (the default one checked).
    function soundOptions() {
        if (!sound.available)
            return [{ label: "PipeWire is not installed (make setup)", value: "" }];
        const opts = [{ label: "\u266a  Play test sound", value: "test" }];
        for (const o of (sound.outputs || []))
            opts.push({ label: (o.default ? "\u2713  " : "     ") + o.description, value: "set:" + o.id });
        if ((sound.outputs || []).length === 0)
            opts.push({ label: "     No outputs (is the TV on?)", value: "" });
        return opts;
    }

    function applySound(v) {
        if (v === "test") {
            soundProc.command = ["lounge-sound", "test"];
            message("Playing a test sound…");
        } else if (v.startsWith("set:")) {
            soundProc.command = ["lounge-sound", "set", v.substring(4)];
        } else {
            return;
        }
        soundProc.running = true;
    }

    Process {
        id: soundStatusProc
        command: ["lounge-sound", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.sound = JSON.parse(text) || {};
                } catch (e) {
                    root.sound = { available: false };
                }
                if (root.picker === "sound") {
                    const keep = root.pickerIndex;
                    root.pickerOptions = root.soundOptions();
                    root.pickerIndex = Math.min(keep, root.pickerOptions.length - 1);
                }
            }
        }
    }

    Process {
        id: soundProc
        stderr: StdioCollector { id: soundErr }
        onExited: code => {
            if (code !== 0)
                root.message("Sound: " + (soundErr.text.trim() || ("error " + code)));
            soundStatusProc.running = true;
        }
    }

    // ---- tiles -----------------------------------------------------------
    // Added tiles first (Enter removes), then installed apps not added yet.
    function tileOptions() {
        const added = Config.tiles || [];
        const opts = added.map(t => ({ label: "\u2715  Remove " + t.label, value: "remove:" + t.id }));
        for (const a of installedApps) {
            if (added.some(t => t.desktop === a.id))
                continue;
            opts.push({ label: "+  " + a.name, sub: a.pwa ? "web app" : "", value: "add:" + a.id });
        }
        if (opts.length === 0)
            opts.push({ label: appsProc.running ? "Looking for applications…" : "No installed applications found", value: "" });
        return opts;
    }

    function applyTile(v) {
        const tiles = Config.tiles || [];
        if (v.startsWith("remove:")) {
            const id = v.substring(7);
            const t = tiles.find(x => x.id === id);
            Settings.set("tiles", tiles.filter(x => x.id !== id));
            message("Tile removed: " + (t ? t.label : id));
        } else if (v.startsWith("add:")) {
            const a = installedApps.find(x => x.id === v.substring(4));
            if (!a)
                return;
            Settings.set("tiles", tiles.concat([{
                id: "tile:" + a.id, label: a.name, cmd: a.cmd, iconPath: a.icon || "", desktop: a.id
            }]));
            message("Tile added: " + a.name);
        }
    }

    Process {
        id: appsProc
        command: ["lounge-apps", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.installedApps = JSON.parse(text) || [];
                } catch (e) {
                    root.installedApps = [];
                }
                if (root.picker === "tiles") {
                    const keep = root.pickerIndex;
                    root.pickerOptions = root.tileOptions();
                    root.pickerIndex = Math.min(keep, root.pickerOptions.length - 1);
                }
            }
        }
    }

    // ---- display ---------------------------------------------------------
    function changeDisplay(mode, scale) {
        if (mode === String(Config.display.mode) && Number(scale) === Number(Config.display.scale))
            return;
        pendingDisplay = { mode: mode, scale: scale, oldMode: String(Config.display.mode), oldScale: Config.display.scale };
        applyProc.command = ["lounge-apply-display", mode, String(scale)];
        applyProc.running = true;
    }

    Process {
        id: applyProc
        stderr: StdioCollector { id: applyErr }
        onExited: code => {
            const p = root.pendingDisplay;
            if (!p)
                return;
            if (code === 0 || (code === 2 && Config.devMode)) {
                if (code !== 0)
                    root.message("Dev mode: display change simulated");
                confirmDialog.open(p.mode + "  ·  scale " + p.scale);
            } else {
                root.pendingDisplay = null;
                root.message("Cannot change display: " + (applyErr.text.trim() || ("error " + code)));
            }
        }
    }

    Process {
        id: revertProc
    }

    Process {
        id: modesProc
        command: ["lounge-apply-display", "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const modes = text.split("\n").map(s => s.trim()).filter(s => /^\d+x\d+@\d+$/.test(s));
                if (modes.length > 0)
                    root.availableModes = modes;
            }
        }
    }

    Process {
        id: infoProc
        command: ["lounge-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {};
                for (const line of text.split("\n")) {
                    const i = line.indexOf("=");
                    if (i > 0)
                        out[line.substring(0, i)] = line.substring(i + 1);
                }
                root.info = out;
            }
        }
    }

    FileView {
        id: versionFile
        path: Quickshell.shellPath("VERSION")
        blockLoading: true
    }

    // ---- input -----------------------------------------------------------
    function handleAction(a) {
        if (confirmDialog.visible)
            return confirmDialog.handleAction(a);
        if (picker === "startDir")
            return dirPicker.handleAction(a);
        if (picker === "wifi")
            return wifiPanel.handleAction(a);
        if (picker === "about") {
            if (a === "back" || a === "accept")
                picker = "";
            return true;
        }
        if (picker !== "") {
            switch (a) {
            case "up":
                if (pickerIndex > 0) pickerIndex--;
                return true;
            case "down":
                if (pickerIndex < pickerOptions.length - 1) pickerIndex++;
                return true;
            case "accept":
                applyPicker();
                return true;
            case "back":
            case "left":
                picker = "";
                return true;
            }
            return true;
        }
        switch (a) {
        case "up":
            if (index > 0) index--;
            return true;
        case "down":
            if (index < items.length - 1) index++;
            return true;
        case "pageUp":
            index = 0;
            return true;
        case "pageDown":
            index = items.length - 1;
            return true;
        case "accept":
        case "right":
            openPicker(items[index].id);
            return true;
        case "back":
            exitRequested();
            return true;
        }
        return a === "left";
    }

    function stateInfo() {
        return {
            index: index,
            selected: items[index].id,
            picker: picker,
            pickerIndex: pickerIndex,
            pickerOption: pickerOptions[pickerIndex] ? String(pickerOptions[pickerIndex].value) : "",
            pickerLabels: pickerOptions.map(o => o.label),
            confirm: confirmDialog.visible,
            confirmRemaining: confirmDialog.remaining,
            dirPicker: picker === "startDir" ? dirPicker.stateInfo() : null,
            wifi: wifiPanel.stateInfo()
        };
    }

    // ---- layout ----------------------------------------------------------
    Text {
        id: title
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Theme.margin
        text: "Settings"
        color: Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontHuge * 0.75
        font.weight: Font.DemiBold
    }

    Rectangle {
        id: listPanel
        anchors.top: title.bottom
        anchors.left: parent.left
        anchors.bottom: footer.top
        anchors.margins: Theme.margin
        anchors.topMargin: Theme.spacing
        width: root.picker !== "" ? parent.width * 0.5 : parent.width - 2 * Theme.margin
        color: Theme.surface
        radius: Theme.radius

        Behavior on width { NumberAnimation { duration: Theme.animMs } }

        Column {
            anchors.fill: parent
            anchors.margins: Theme.unit
            Repeater {
                model: root.items
                delegate: Rectangle {
                    id: itemRow
                    required property var modelData
                    required property int index
                    readonly property bool current: root.index === index
                    width: parent.width
                    height: Theme.rowHeight
                    radius: Theme.radius
                    color: current ? Theme.accentSoft : "transparent"
                    border.width: current ? Theme.border : 0
                    border.color: Theme.accent

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        text: itemRow.modelData.label
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                        font.weight: itemRow.current ? Font.DemiBold : Font.Normal
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.unit
                        Rectangle {
                            visible: !!itemRow.modelData.swatch
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.fontNormal * 0.8
                            height: width
                            radius: width / 2
                            color: itemRow.modelData.swatch || "transparent"
                        }
                        Text {
                            text: itemRow.modelData.value
                            color: Theme.textDim
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontNormal
                            elide: Text.ElideLeft
                            width: Math.min(implicitWidth, listPanel.width * 0.45)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
                        id: hoverArea
                        // Only real pointer movement selects (see Pointer.qml).
                        onPositionChanged: mouse => {
                            if (Pointer.moved(hoverArea, mouse.x, mouse.y)) {
                                if (root.picker === "") root.index = itemRow.index;
                            }
                        }
                    }
                }
            }
        }
    }

    // Value picker (right side).
    Rectangle {
        id: pickerPanel
        visible: root.picker !== "" && root.picker !== "startDir" && root.picker !== "about" && root.picker !== "wifi"
        anchors.top: listPanel.top
        anchors.bottom: listPanel.bottom
        anchors.left: listPanel.right
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacing
        anchors.rightMargin: Theme.margin
        color: Theme.surface
        radius: Theme.radius
        border.width: Math.max(1, Theme.border / 2)
        border.color: Theme.accent

        ListView {
            id: pickerList
            anchors.fill: parent
            anchors.margins: Theme.unit
            clip: true
            model: root.pickerOptions
            currentIndex: root.pickerIndex
            highlightMoveDuration: Theme.animMs
            highlightResizeDuration: 0
            keyNavigationEnabled: false
            highlight: Rectangle {
                color: Theme.accentSoft
                radius: Theme.radius
                border.width: Theme.border
                border.color: Theme.accent
            }
            delegate: Item {
                id: optRow
                required property var modelData
                required property int index
                width: ListView.view.width
                height: Theme.rowHeight
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacing
                    Rectangle {
                        visible: !!optRow.modelData.swatch
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.fontNormal * 0.8
                        height: width
                        radius: width / 2
                        color: optRow.modelData.swatch || "transparent"
                    }
                    Text {
                        text: optRow.modelData.label
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!optRow.modelData.sub
                        text: optRow.modelData.sub || ""
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSmall
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
                    id: hoverArea
                    // Only real pointer movement selects (see Pointer.qml).
                    onPositionChanged: mouse => {
                        if (Pointer.moved(hoverArea, mouse.x, mouse.y)) {
                            root.pickerIndex = optRow.index;
                        }
                    }
                }
            }
        }
    }

    // About panel.
    Rectangle {
        visible: root.picker === "about"
        anchors.top: listPanel.top
        anchors.bottom: listPanel.bottom
        anchors.left: listPanel.right
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacing
        anchors.rightMargin: Theme.margin
        color: Theme.surface
        radius: Theme.radius

        Column {
            anchors.fill: parent
            anchors.margins: Theme.spacing
            spacing: Theme.unit * 1.5
            Logo {
                // Chair + name are 1553 SVG units wide for 209 high: fit the panel.
                size: Math.min(Theme.unit * 9, parent.width * 209 / 1553)
                wordmark: true
            }
            Item { width: 1; height: Theme.unit }
            Repeater {
                model: [
                    ["Lounge Shell", root.version || "?"],
                    ["Quickshell", root.info.quickshell || "…"],
                    ["Hostname", root.info.hostname || "…"],
                    ["IP address", root.info.ip || "…"]
                ]
                delegate: Column {
                    required property var modelData
                    Text {
                        text: modelData[0]
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSmall
                    }
                    Text {
                        text: modelData[1]
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                    }
                }
            }
        }
    }

    // Directory picker (full view).
    Rectangle {
        anchors.fill: parent
        visible: root.picker === "startDir"
        color: Theme.background
        z: 10

        FileBrowser {
            id: dirPicker
            anchors.fill: parent
            pickMode: true
            reloadId: "dirPicker"
            onExitRequested: root.picker = ""
            onPicked: path => {
                Settings.set("files.startDir", path);
                root.picker = "";
                root.message("Start directory: " + root.prettyPath(path));
            }
        }
    }

    // Wi-Fi (full view).
    WifiPanel {
        id: wifiPanel
        anchors.fill: parent
        visible: false
        z: 10
        onClosed: root.picker = ""
        onMessage: text => root.message(text)
        onFocusReleased: root.focusReleased()
    }

    Text {
        id: footer
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: Theme.margin
        text: root.picker === "" ? "Enter: change   ·   Back: menu" : "Enter: apply   ·   Back: cancel"
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }

    ConfirmDisplayDialog {
        id: confirmDialog
        onKeep: {
            const p = root.pendingDisplay;
            root.pendingDisplay = null;
            if (p)
                Settings.setMany([["display.mode", p.mode], ["display.scale", p.scale]]);
        }
        onRevert: {
            const p = root.pendingDisplay;
            root.pendingDisplay = null;
            if (p) {
                revertProc.command = ["lounge-apply-display", p.oldMode, String(p.oldScale)];
                revertProc.running = true;
            }
        }
    }
}
