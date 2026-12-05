import QtQuick
import qs

// Small round icon button (corner of the main menu).
Rectangle {
    id: root

    property string iconName: "app"
    property bool selected: false

    signal hovered()

    width: Theme.cornerIcon
    height: width
    radius: width / 2
    color: selected ? Theme.surfaceHigh : Theme.surface
    border.width: Theme.border
    border.color: selected ? Theme.accent : "transparent"
    scale: selected ? 1.1 : 1.0

    Behavior on scale { NumberAnimation { duration: Theme.animMs } }

    Icon {
        anchors.centerIn: parent
        name: root.iconName
        size: root.width * 0.55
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
