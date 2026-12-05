import QtQuick
import qs

// Large application tile on the main menu.
Rectangle {
    id: root

    property string label: ""
    property string iconName: "app"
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
            name: root.iconName
            size: Theme.tileIcon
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
