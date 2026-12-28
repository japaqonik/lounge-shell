import QtQuick
import Quickshell
import qs
import qs.components

// Main menu: large application tiles + small corner icons (Settings, Power).
// Two focus zones: "tiles" and "corner"; Up/Down switches between them.
Item {
    id: root

    property string zone: "tiles"
    property int tileIndex: 0
    property int cornerIndex: 0

    readonly property var apps: Config.apps || []
    readonly property bool grid: Config.ui.layout === "grid"
    // Tiles that fit side by side (a selected tile grows by 6 %); more tiles
    // wrap into further rows, also in "row" layout.
    readonly property int fit: Math.max(1, Math.floor((width - 2 * Theme.margin + Theme.spacing * 2)
                                                      / (Theme.tileWidth * 1.06 + Theme.spacing * 2)))
    readonly property int columns: Math.min(fit, grid ? Math.max(1, Math.min(Config.ui.gridColumns || 4, apps.length))
                                                      : Math.max(1, apps.length))
    readonly property var corner: [
        { id: "settings", icon: "settings", label: "Settings" },
        { id: "power", icon: "power", label: "Power" }
    ]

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

    function handleAction(a) {
        clampTile();
        if (zone === "tiles") {
            switch (a) {
            case "left":
                if (tileIndex % columns > 0) tileIndex--;
                return true;
            case "right":
                if (tileIndex % columns < columns - 1 && tileIndex < apps.length - 1) tileIndex++;
                return true;
            case "up":
                if (tileIndex >= columns) tileIndex -= columns;
                else zone = "corner";
                return true;
            case "down":
                if (tileIndex + columns < apps.length) tileIndex += columns;
                return true;
            case "accept":
                activateTile(tileIndex);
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
            index: zone === "tiles" ? tileIndex : cornerIndex,
            selected: zone === "tiles" ? (apps[tileIndex] ? apps[tileIndex].id : "") : corner[cornerIndex].id,
            labels: apps.map(a => a.label || a.id),
            columns: columns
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

    Grid {
        id: tiles
        anchors.centerIn: parent
        columns: root.columns
        spacing: Theme.spacing * 2

        Repeater {
            model: root.apps
            delegate: Tile {
                required property var modelData
                required property int index
                label: modelData.label || modelData.id
                iconName: modelData.icon || "app"
                iconPath: modelData.iconPath || ""
                selected: root.zone === "tiles" && root.tileIndex === index
                onHovered: { root.zone = "tiles"; root.tileIndex = index; }
            }
        }
    }

    Text {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: Theme.margin
        text: "Arrows: move   ·   Enter: open   ·   Up: settings & power"
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }
}
