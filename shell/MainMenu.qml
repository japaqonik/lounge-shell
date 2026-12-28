import QtQuick
import Quickshell
import qs
import qs.components

// Main menu: a carousel of application tiles under a fixed focus frame in the
// middle, small corner icons (Settings, Power) above, and the app running in
// the background below. Zones: "tiles", "corner" (Up) and "running" (Down,
// only while an app runs in the background).
Item {
    id: root

    property string zone: "tiles"
    property int tileIndex: 0
    property int cornerIndex: 0
    property int panelIndex: 0           // running panel: 0 Return, 1 Close

    readonly property var apps: Config.apps || []
    readonly property var corner: [
        { id: "settings", icon: "settings", label: "Settings" },
        { id: "power", icon: "power", label: "Power" }
    ]
    readonly property var panelButtons: ["return", "close"]
    readonly property bool hasBackground: AppRunner.background

    signal openView(string view)
    signal launchApp(string appId)
    signal openSettings()
    signal openPower()

    function clampTile() {
        tileIndex = Math.max(0, Math.min(tileIndex, apps.length - 1));
    }

    function activateTile(i) {
        const app = apps[i];
        if (!app)
            return;
        if (app.view)
            openView(app.view);
        else
            launchApp(app.id);
    }

    function activateCorner(i) {
        if (corner[i].id === "settings")
            openSettings();
        else
            openPower();
    }

    function activatePanel(i) {
        if (panelButtons[i] === "return") {
            zone = "tiles";
            AppRunner.restore();
        } else {
            AppRunner.close();
        }
    }

    // The running panel goes away with the app.
    onHasBackgroundChanged: if (!hasBackground && zone === "running") zone = "tiles"

    function handleAction(a) {
        clampTile();
        if (zone === "tiles") {
            switch (a) {
            case "left":
                if (tileIndex > 0) tileIndex--;
                return true;
            case "right":
                if (tileIndex < apps.length - 1) tileIndex++;
                return true;
            case "up":
                zone = "corner";
                return true;
            case "down":
                if (hasBackground) {
                    zone = "running";
                    panelIndex = 0;
                }
                return true;
            case "accept":
                activateTile(tileIndex);
                return true;
            }
        } else if (zone === "running") {
            switch (a) {
            case "left":
                if (panelIndex > 0) panelIndex--;
                return true;
            case "right":
                if (panelIndex < panelButtons.length - 1) panelIndex++;
                return true;
            case "up":
            case "back":
                zone = "tiles";
                return true;
            case "down":
                return true;
            case "accept":
                activatePanel(panelIndex);
                return true;
            }
        } else {
            switch (a) {
            case "left":
                if (cornerIndex > 0) cornerIndex--;
                return true;
            case "right":
                if (cornerIndex < corner.length - 1) cornerIndex++;
                return true;
            case "down":
                zone = "tiles";
                return true;
            case "up":
                return true;
            case "accept":
                activateCorner(cornerIndex);
                return true;
            }
        }
        // "back" does nothing on the main menu.
        return a === "back";
    }

    function stateInfo() {
        return {
            zone: zone,
            index: zone === "tiles" ? tileIndex : zone === "running" ? panelIndex : cornerIndex,
            selected: zone === "tiles" ? (apps[tileIndex] ? apps[tileIndex].id : "")
                    : zone === "running" ? panelButtons[panelIndex] : corner[cornerIndex].id,
            labels: apps.map(a => a.label || a.id),
            centered: Math.abs(strip.currentItem ? strip.currentItem.x - strip.contentX
                                                   + strip.currentItem.width / 2 - strip.width / 2 : 0) < 2,
            background: hasBackground ? AppRunner.currentApp : ""
        };
    }

    // Top-left corner: logo, on the same line as the clock.
    Logo {
        anchors.left: parent.left
        anchors.leftMargin: Theme.margin
        anchors.verticalCenter: cornerRow.verticalCenter
        size: Theme.cornerIcon * 0.8
        wordmark: true
    }

    // Top-right corner: clock, Settings, Power.
    Row {
        id: cornerRow
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Theme.margin
        spacing: Theme.spacing

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: Config.ui.clock
            text: Qt.formatTime(clock.date, Config.ui.clock24h ? "HH:mm" : "h:mm AP")
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
            rightPadding: Theme.spacing

            SystemClock {
                id: clock
                precision: SystemClock.Minutes
            }
        }

        Repeater {
            model: root.corner
            delegate: RoundIcon {
                required property var modelData
                required property int index
                anchors.verticalCenter: parent.verticalCenter
                iconName: modelData.icon
                selected: root.zone === "corner" && root.cornerIndex === index
                onHovered: { root.zone = "corner"; root.cornerIndex = index; }
            }
        }
    }

    // Selected corner icon label (small, under the row).
    Text {
        anchors.top: cornerRow.bottom
        anchors.right: cornerRow.right
        anchors.topMargin: Theme.unit
        visible: root.zone === "corner"
        text: root.corner[root.cornerIndex].label
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }

    // Carousel: the selected tile always sits in the middle, under the frame.
    ListView {
        id: strip
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        height: Theme.tileHeight + 2 * frame.gap + 2 * Theme.border
        orientation: ListView.Horizontal
        spacing: Theme.spacing * 2
        interactive: false
        model: root.apps
        currentIndex: root.tileIndex
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: (width - Theme.tileWidth) / 2
        preferredHighlightEnd: (width + Theme.tileWidth) / 2
        highlightMoveDuration: Theme.animMs * 1.5
        highlightMoveVelocity: -1

        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            readonly property bool current: index === root.tileIndex
            width: Theme.tileWidth
            height: strip.height

            Tile {
                anchors.centerIn: parent
                label: slot.modelData.label || slot.modelData.id
                iconName: slot.modelData.icon || "app"
                iconPath: slot.modelData.iconPath || ""
                ownFrame: false
                selected: root.zone === "tiles" && slot.current
                running: AppRunner.busy && AppRunner.currentApp === slot.modelData.id
                opacity: slot.current ? 1.0 : 0.55
                Behavior on opacity { NumberAnimation { duration: Theme.animMs } }
                onHovered: if (slot.current) root.zone = "tiles"
            }

            // A click on a side tile brings it to the middle; on the middle
            // one it falls through to shell.qml (Enter).
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: mouse => {
                    if (slot.current) {
                        mouse.accepted = false;
                    } else {
                        root.zone = "tiles";
                        root.tileIndex = slot.index;
                    }
                }
            }
        }

        // Wheel / touchpad: one tile per notch.
        property real wheelSum: 0
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            z: -1
            onWheel: wheel => {
                strip.wheelSum += (wheel.angleDelta.x !== 0 ? -wheel.angleDelta.x : -wheel.angleDelta.y);
                while (Math.abs(strip.wheelSum) >= 120) {
                    root.zone = "tiles";
                    root.handleAction(strip.wheelSum > 0 ? "right" : "left");
                    strip.wheelSum -= strip.wheelSum > 0 ? 120 : -120;
                }
            }
        }
    }

    // Fixed focus frame in the middle of the screen.
    Rectangle {
        id: frame
        readonly property real gap: Theme.unit * 1.5
        anchors.centerIn: strip
        width: Theme.tileWidth + 2 * gap
        height: Theme.tileHeight + 2 * gap
        radius: Theme.radius + gap
        color: "transparent"
        border.width: Theme.border
        border.color: Theme.accent
        opacity: root.zone === "tiles" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.animMs } }
    }

    // The app in the background (Down): Return or Close.
    Rectangle {
        id: panel
        readonly property var app: AppRunner.findApp(AppRunner.currentApp)
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Theme.margin, Theme.tileWidth * 3.6)
        height: Theme.tileHeight * 0.62
        y: root.zone === "running" ? parent.height - height - Theme.margin : parent.height + Theme.border
        radius: Theme.radius
        color: Theme.surfaceHigh
        border.width: Theme.border
        border.color: Theme.accent
        visible: y < parent.height
        Behavior on y { NumberAnimation { duration: Theme.animMs; easing.type: Easing.OutCubic } }

        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacing * 1.5
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacing

            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.tileIcon * 0.8
                height: width
                Icon {
                    anchors.centerIn: parent
                    visible: !panelIcon.visible
                    name: panel.app && panel.app.icon ? panel.app.icon : "app"
                    size: parent.width
                }
                Image {
                    id: panelIcon
                    anchors.fill: parent
                    visible: !!(panel.app && panel.app.iconPath) && status !== Image.Error
                    source: panel.app && panel.app.iconPath ? "file://" + panel.app.iconPath : ""
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.unit
                width: panel.width - buttonRow.width - Theme.tileIcon * 0.8 - Theme.spacing * 5
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: AppRunner.labelFor(AppRunner.currentApp)
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontLarge
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: AppRunner.phase === "closing" ? "Closing…" : "In the background (media paused)"
                    color: Theme.textDim
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                }
            }
        }

        Row {
            id: buttonRow
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacing * 1.5
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacing

            Repeater {
                model: [{ label: "Return" }, { label: "Close", danger: true }]
                delegate: DialogButton {
                    required property var modelData
                    required property int index
                    label: modelData.label
                    danger: modelData.danger === true
                    selected: root.zone === "running" && root.panelIndex === index
                    onHovered: { root.zone = "running"; root.panelIndex = index; }
                }
            }
        }
    }

    Text {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: Theme.margin
        visible: root.zone !== "running"
        text: "Arrows: move   ·   Enter: open   ·   Up: settings & power"
              + (root.hasBackground ? "   ·   Down: " + AppRunner.labelFor(AppRunner.currentApp) + " (running)" : "")
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }
}
