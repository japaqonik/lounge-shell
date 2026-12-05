import QtQuick
import qs

// Button used in modal dialogs.
Rectangle {
    id: root

    property string label: ""
    property bool selected: false
    property bool danger: false

    signal hovered()

    width: Math.max(Theme.unit * 26, labelText.implicitWidth + Theme.spacing * 2)
    height: Theme.rowHeight
    radius: Theme.radius
    color: selected ? (danger ? Theme.danger : Theme.accent) : Theme.surfaceHigh
    border.width: Theme.border
    border.color: selected ? Theme.text : "transparent"

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.label
        color: root.selected ? Theme.background : Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontNormal
        font.weight: Font.DemiBold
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
