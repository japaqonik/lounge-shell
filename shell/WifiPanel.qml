import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components

// Wi-Fi settings (full view, opened from Settings). Talks to NetworkManager
// through lounge-wifi.
//
// Rows: "Wi-Fi  On/Off" (Enter toggles), then the networks: the connected one
// first, then by signal. Enter on a network connects; a new secured network
// asks for the password (typed on the remote's keyboard). Enter on the
// connected network offers to forget it. Back closes the panel.
Item {
    id: root

    property var status: ({})            // lounge-wifi status
    property var networks: []
    property int index: 0
    property string busyText: ""          // "Connecting to …" while an action runs
    property string dialog: ""            // "" | "password" | "forget"
    property string dialogSsid: ""
    property int dialogButton: 0          // forget dialog: 0 Cancel, 1 Forget
    property string lastResult: ""        // for tests: "ok:<what>" or "error:<message>"

    signal closed()
    signal message(string text)
    // The password field had the keyboard focus; the launcher takes it back.
    signal focusReleased()

    readonly property var rows: {
        const out = [{ kind: "radio" }];
        if (status.radio)
            for (const n of networks)
                out.push({ kind: "net", net: n });
        return out;
    }

    // Short state for the Settings list.
    readonly property string summary: status.available === undefined ? "…"
        : !status.available ? "Not available"
        : !status.radio ? "Off"
        : status.ssid ? status.ssid : "Not connected"

    // ---- lifecycle -------------------------------------------------------
    function open() {
        index = 0;
        dialog = "";
        refresh();
        visible = true;
    }

    function close() {
        closeDialog();
        visible = false;
        closed();
    }

    function refresh() {
        if (!statusProc.running)
            statusProc.running = true;
        if (!listProc.running)
            listProc.running = true;
    }

    function refreshStatus() {
        if (!statusProc.running)
            statusProc.running = true;
    }

    // ---- actions ---------------------------------------------------------
    function run(args, text, what, stdinText) {
        if (actionProc.running)
            return;
        busyText = text;
        actionProc.what = what;
        actionProc.stdinText = stdinText || "";
        actionProc.command = ["lounge-wifi"].concat(args);
        actionProc.running = true;
    }

    function activate() {
        const r = rows[index];
        if (!r || actionProc.running)
            return;
        if (r.kind === "radio") {
            run(["radio", status.radio ? "off" : "on"], status.radio ? "Turning Wi-Fi off…" : "Turning Wi-Fi on…",
                "radio");
            return;
        }
        const n = r.net;
        if (n.inUse) {
            dialogSsid = n.ssid;
            dialogButton = 0;
            dialog = "forget";
        } else if (n.secure && !n.saved) {
            dialogSsid = n.ssid;
            dialog = "password";
            passInput.text = "";
            passInput.forceActiveFocus();
        } else {
            run(["connect", n.ssid], "Connecting to " + n.ssid + "…", "connect:" + n.ssid);
        }
    }

    function submitPassword() {
        const ssid = dialogSsid;
        const pw = passInput.text;
        if (pw === "")
            return;
        closeDialog();
        run(["connect", ssid, "--password-stdin"], "Connecting to " + ssid + "…", "connect:" + ssid, pw + "\n");
    }

    function closeDialog() {
        const hadFocus = dialog === "password";
        dialog = "";
        passInput.text = "";
        if (hadFocus) {
            passInput.focus = false;
            focusReleased();
        }
    }

    // For scripted tests (dev IPC): types into the password field.
    function typeText(t) {
        if (dialog !== "password")
            return false;
        passInput.insert(passInput.cursorPosition, t);
        return true;
    }

    // ---- input -----------------------------------------------------------
    function handleAction(a) {
        if (dialog === "password") {
            if (a === "back")
                closeDialog();
            else if (a === "accept")
                submitPassword();
            return true;
        }
        if (dialog === "forget") {
            switch (a) {
            case "left":
                dialogButton = 0;
                break;
            case "right":
                dialogButton = 1;
                break;
            case "accept":
                if (dialogButton === 1)
                    run(["forget", dialogSsid], "Forgetting " + dialogSsid + "…", "forget:" + dialogSsid);
                closeDialog();
                break;
            case "back":
                closeDialog();
                break;
            }
            return true;
        }
        switch (a) {
        case "up":
            if (index > 0) index--;
            return true;
        case "down":
            if (index < rows.length - 1) index++;
            return true;
        case "pageUp":
            index = 0;
            return true;
        case "pageDown":
            index = rows.length - 1;
            return true;
        case "accept":
            activate();
            return true;
        case "back":
            close();
            return true;
        }
        return true;
    }

    function stateInfo() {
        const r = rows[index];
        return {
            open: visible,
            index: index,
            selected: !r ? "" : r.kind === "radio" ? "<radio>" : r.net.ssid,
            rows: rows.map(x => x.kind === "radio" ? "<radio>" : x.net.ssid),
            status: status,
            summary: summary,
            busy: busyText,
            dialog: dialog,
            dialogButton: dialogButton,
            lastResult: lastResult
        };
    }

    // ---- processes -------------------------------------------------------
    Process {
        id: statusProc
        command: ["lounge-wifi", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.status = JSON.parse(text);
                } catch (e) {
                    root.status = { available: false };
                }
            }
        }
    }

    Process {
        id: listProc
        command: ["lounge-wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try {
                    list = JSON.parse(text) || [];
                } catch (e) {
                    list = [];
                }
                const sel = root.rows[root.index];
                const selSsid = sel && sel.kind === "net" ? sel.net.ssid : "";
                root.networks = list;
                // Keep the selection on the same network when the order changes.
                if (selSsid !== "") {
                    const i = root.rows.findIndex(r => r.kind === "net" && r.net.ssid === selSsid);
                    root.index = i >= 0 ? i : Math.min(root.index, root.rows.length - 1);
                } else {
                    root.index = Math.min(root.index, root.rows.length - 1);
                }
            }
        }
    }

    Process {
        id: actionProc
        property string what: ""
        property string stdinText: ""
        stdinEnabled: true
        stderr: StdioCollector { id: actionErr }
        onStarted: {
            if (stdinText !== "") {
                write(stdinText);
                stdinText = "";
            }
            stdinEnabled = false;          // closes stdin
        }
        onExited: code => {
            stdinEnabled = true;
            root.busyText = "";
            const w = what;
            if (code === 0) {
                root.lastResult = "ok:" + w;
                if (w.startsWith("connect:"))
                    root.message("Connected to " + w.substring(8));
                else if (w.startsWith("forget:"))
                    root.message("Forgot " + w.substring(7));
            } else {
                const err = actionErr.text.trim() || ("error " + code);
                root.lastResult = "error:" + err;
                root.message("Wi-Fi: " + err);
            }
            root.refresh();
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: root.visible && root.dialog === ""
        onTriggered: if (!actionProc.running) root.refresh()
    }

    // ---- layout ----------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Text {
        id: title
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Theme.margin
        text: "Wi-Fi"
        color: Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontHuge * 0.75
        font.weight: Font.DemiBold
    }

    Text {
        id: statusLine
        anchors.top: title.bottom
        anchors.left: title.left
        anchors.topMargin: Theme.unit
        text: root.busyText !== "" ? root.busyText
            : root.status.available === false ? "NetworkManager is not available"
            : !root.status.radio ? "Wi-Fi is off"
            : root.status.ssid ? "Connected to " + root.status.ssid + (root.status.ip ? "   ·   " + root.status.ip : "")
            : "Not connected"
        color: root.busyText !== "" ? Theme.accent : Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontNormal
    }

    Rectangle {
        id: listPanel
        anchors.top: statusLine.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footer.top
        anchors.margins: Theme.margin
        anchors.topMargin: Theme.spacing
        color: Theme.surface
        radius: Theme.radius

        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: Theme.unit
            clip: true
            model: root.rows
            currentIndex: root.index
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: Theme.animMs
            highlightResizeDuration: 0
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: Theme.rowHeight * 2
            preferredHighlightEnd: height - Theme.rowHeight * 2
            keyNavigationEnabled: false

            highlight: Rectangle {
                color: Theme.accentSoft
                radius: Theme.radius
                border.width: Theme.border
                border.color: Theme.accent
            }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool isRadio: modelData.kind === "radio"
                readonly property var net: modelData.net || ({})
                width: ListView.view.width
                height: Theme.rowHeight

                Icon {
                    id: rowIcon
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacing
                    size: Math.round(Theme.fontNormal * 1.15)
                    name: row.isRadio ? "power" : "wifi"
                    opacity: row.isRadio || row.net.signal >= 50 ? 1 : row.net.signal >= 25 ? 0.7 : 0.45
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: rowIcon.right
                    anchors.right: rightSide.left
                    anchors.leftMargin: Math.round(Theme.fontNormal * 0.6)
                    anchors.rightMargin: Theme.spacing
                    text: row.isRadio ? "Wi-Fi" : row.net.ssid
                    elide: Text.ElideRight
                    color: !row.isRadio && row.net.inUse ? Theme.accent : Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                    font.weight: row.ListView.isCurrentItem ? Font.DemiBold : Font.Normal
                }

                Row {
                    id: rightSide
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacing

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: row.isRadio || row.net.inUse || row.net.saved
                        text: row.isRadio ? (root.status.radio ? "On" : "Off")
                            : row.net.inUse ? "Connected" : "Saved"
                        color: row.isRadio ? Theme.text : Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: row.isRadio ? Theme.fontNormal : Theme.fontSmall
                    }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !row.isRadio && row.net.secure
                        size: Math.round(Theme.fontNormal * 0.9)
                        name: "lock"
                        opacity: 0.7
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !row.isRadio
                        text: (row.net.signal || 0) + "%"
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSmall
                        width: Theme.fontNormal * 2.6
                        horizontalAlignment: Text.AlignRight
                    }
                }

                MouseArea {
                    id: hoverArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
                    // Only real pointer movement selects (see Pointer.qml).
                    onPositionChanged: mouse => {
                        if (Pointer.moved(hoverArea, mouse.x, mouse.y) && root.dialog === "")
                            root.index = row.index;
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: Theme.rowHeight
            visible: root.status.radio === true && root.networks.length === 0
            text: "Searching for networks…"
            color: Theme.textDim
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
        }
    }

    Text {
        id: footer
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: Theme.margin
        text: "Enter: connect / toggle   ·   Enter on the connected network: forget   ·   Back: settings"
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }

    // Password for a new secured network.
    Modal {
        id: passwordModal
        visible: root.dialog === "password"
        panelWidth: Theme.unit * 130
        panelHeight: Theme.unit * 44

        Column {
            anchors.centerIn: parent
            width: parent.width - Theme.spacing * 4
            spacing: Theme.spacing * 1.5

            Text {
                text: "Password for " + root.dialogSsid
                width: parent.width
                elide: Text.ElideRight
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLarge
                font.weight: Font.DemiBold
            }
            Rectangle {
                width: parent.width
                height: Theme.rowHeight
                radius: Theme.radius
                color: Theme.background
                border.width: Theme.border
                border.color: Theme.accent

                TextInput {
                    id: passInput
                    anchors.fill: parent
                    anchors.leftMargin: Theme.spacing
                    anchors.rightMargin: Theme.spacing
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    color: Theme.text
                    selectionColor: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                    clip: true
                    onAccepted: root.submitPassword()
                }
            }
            Text {
                text: "Type on the keyboard   ·   Enter: connect   ·   Esc: cancel"
                color: Theme.textDim
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSmall
            }
        }
    }

    // Forget the connected network.
    Modal {
        visible: root.dialog === "forget"
        panelWidth: Theme.unit * 130
        panelHeight: Theme.unit * 44

        Column {
            anchors.centerIn: parent
            spacing: Theme.spacing * 2

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Forget " + root.dialogSsid + "?"
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLarge
                font.weight: Font.DemiBold
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "The Pi disconnects and the saved password is deleted."
                color: Theme.textDim
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSmall
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.spacing * 2
                DialogButton {
                    label: "Cancel"
                    selected: root.dialogButton === 0
                    onHovered: root.dialogButton = 0
                }
                DialogButton {
                    label: "Forget"
                    danger: true
                    selected: root.dialogButton === 1
                    onHovered: root.dialogButton = 1
                }
            }
        }
    }
}
