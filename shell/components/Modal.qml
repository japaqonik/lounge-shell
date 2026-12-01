import QtQuick
import qs

// Full-window scrim with a centered panel. Content goes into the panel.
Item {
    id: root

    default property alias content: panel.data
    property real panelWidth: Theme.unit * 110
    property real panelHeight: Theme.unit * 50

    anchors.fill: parent
    visible: false
    z: 100

    Rectangle {
        anchors.fill: parent
        color: Theme.scrim
        // Block hover for the view below; clicks fall through to the button mapper.
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
    }

    Rectangle {
        id: panel
        anchors.centerIn: parent
        width: root.panelWidth
        height: root.panelHeight
        radius: Theme.radius * 1.5
        color: Theme.surface
        border.width: Math.max(1, Theme.border / 2)
        border.color: Theme.surfaceHigh
    }
}
