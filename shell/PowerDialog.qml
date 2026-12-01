import QtQuick
import Quickshell.Io
import qs
import qs.components

// Power confirmation: Cancel (default) / Restart / Power off.
Modal {
    id: root

    property int buttonIndex: 0
    property string lastAction: ""      // for tests: "", "cancel", "reboot", "poweroff"
    readonly property var buttons: [
        { id: "cancel", label: "Cancel" },
        { id: "reboot", label: "Restart" },
        { id: "poweroff", label: "Power off" }
    ]

    panelWidth: Theme.unit * 120
    panelHeight: Theme.unit * 38

    function open() {
        buttonIndex = 0;
        visible = true;
    }

    function choose(i) {
        const id = buttons[i].id;
        lastAction = id;
        visible = false;
        if (id === "cancel")
            return;
        const cmd = id === "reboot" ? Config.power.reboot : Config.power.poweroff;
        console.info("lounge: power action " + id + ": " + JSON.stringify(cmd));
        proc.command = cmd;
        proc.running = true;
    }

    function handleAction(a) {
        switch (a) {
        case "left":
            if (buttonIndex > 0) buttonIndex--;
            return true;
        case "right":
            if (buttonIndex < buttons.length - 1) buttonIndex++;
            return true;
        case "accept":
            choose(buttonIndex);
            return true;
        case "back":
        case "home":
            choose(0);
            return true;
        }
        return true;
    }

    Process { id: proc }

    Column {
        anchors.centerIn: parent
        spacing: Theme.spacing * 2

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Power"
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
            font.weight: Font.DemiBold
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.spacing * 2
            Repeater {
                model: root.buttons
                delegate: DialogButton {
                    required property var modelData
                    required property int index
                    label: modelData.label
                    danger: modelData.id !== "cancel"
                    selected: root.buttonIndex === index
                    onHovered: root.buttonIndex = index
                    onClicked: root.choose(index)
                }
            }
        }
    }
}
