import QtQuick

// White SVG icon from assets/icons/<name>.svg (falls back to "app").
Image {
    id: root

    property string name: "app"
    property real size: 48

    readonly property var known: ["globe", "folder", "settings", "power", "play", "youtube", "app",
                                    "file", "film", "music", "image", "usb", "up", "check",
                                    "wifi", "lock", "terminal"]

    width: size
    height: size
    sourceSize.width: size
    sourceSize.height: size
    fillMode: Image.PreserveAspectFit
    smooth: true
    source: Qt.resolvedUrl("../assets/icons/" + (known.indexOf(name) >= 0 ? name : "app") + ".svg")
}
