import QtQuick
import qs

// Large application tile on the main menu.
Rectangle {
    id: root

    property string label: ""
    property string iconName: "app"
    property string iconPath: ""         // app icon file (PNG/SVG) instead of iconName
    property bool selected: false

    signal hovered()

    width: Theme.tileWidth
    height: Theme.tileHeight
    radius: Theme.radius
    color: selected ? Theme.surfaceHigh : Theme.surface
    border.width: Theme.border
    border.color: selected ? Theme.accent : "transparent"
    scale: selected ? 1.06 : 1.0

    Behavior on scale { NumberAnimation { duration: Theme.animMs } }

    Column {
        anchors.centerIn: parent
        spacing: Theme.spacing

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.iconPath === "" || appIcon.status === Image.Error
            name: root.iconName
            size: Theme.tileIcon
            opacity: root.selected ? 1.0 : 0.85
        }

        // Colored icon of an installed application (Settings → Tiles).
        Image {
            id: appIcon
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.iconPath !== "" && status !== Image.Error
            source: root.iconPath !== "" ? "file://" + root.iconPath : ""
            width: Theme.tileIcon
            height: Theme.tileIcon
            sourceSize.width: Theme.tileIcon * 2
            sourceSize.height: Theme.tileIcon * 2
            fillMode: Image.PreserveAspectFit
            smooth: true
            asynchronous: true
            opacity: root.selected ? 1.0 : 0.85
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.width - 2 * Theme.spacing
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.label
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
            font.weight: root.selected ? Font.DemiBold : Font.Normal
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        id: hoverArea
        // Only real pointer movement selects (see Pointer.qml).
        onPositionChanged: mouse => {
            if (Pointer.moved(hoverArea, mouse.x, mouse.y)) {
                root.hovered();
            }
        }
        acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
    }
}
