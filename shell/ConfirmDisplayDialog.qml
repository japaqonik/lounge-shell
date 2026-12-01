import QtQuick
import qs
import qs.components

// "Keep this display setting?" with a countdown. Revert is the default and
// also happens on timeout, so an unsupported mode fixes itself.
Modal {
    id: root

    property int seconds: Config.display.confirmSeconds || 15
    property int remaining: seconds
    property int buttonIndex: 0          // 0 = Revert, 1 = Keep
    property string description: ""

    signal keep()
    signal revert()

    panelWidth: Theme.unit * 120
    panelHeight: Theme.unit * 48

    function open(desc) {
        description = desc || "";
        remaining = seconds;
        buttonIndex = 0;
        visible = true;
        countdown.restart();
    }

    function close(kept) {
        if (!visible)
            return;
        countdown.stop();
        visible = false;
        if (kept)
            keep();
        else
            revert();
    }

    function handleAction(a) {
        switch (a) {
        case "left":
            buttonIndex = 0;
            return true;
        case "right":
            buttonIndex = 1;
            return true;
        case "accept":
            close(buttonIndex === 1);
            return true;
        case "back":
        case "home":
            close(false);
            return true;
        }
        return true;   // modal: swallow everything else
    }

    Timer {
        id: countdown
        interval: 1000
        repeat: true
        onTriggered: {
            root.remaining--;
            if (root.remaining <= 0)
                root.close(false);
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: Theme.spacing * 1.5

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Keep this display setting?"
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
            font.weight: Font.DemiBold
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.description
            color: Theme.textDim
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Reverting in " + root.remaining + " s"
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing * 2
            DialogButton {
                label: "Revert"
                selected: root.buttonIndex === 0
                onHovered: root.buttonIndex = 0
                onClicked: root.close(false)
            }
            DialogButton {
                label: "Keep"
                selected: root.buttonIndex === 1
                onHovered: root.buttonIndex = 1
                onClicked: root.close(true)
            }
        }
    }
}
