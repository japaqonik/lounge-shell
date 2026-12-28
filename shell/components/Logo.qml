import QtQuick
import qs

// The Lounge Shell logo: a lounge chair (SVG) with one tile sitting in it.
// The tile is a plain Rectangle, so it follows the accent color from settings.
// `size` is the height of the chair; `wordmark` adds the name next to it.
Item {
    id: root

    property real size: 64
    property bool wordmark: false

    // SVG units: the chair's viewBox is "-60 -160 216 209".
    readonly property real u: size / 209

    implicitWidth: wordmark ? name.x + name.width : 216 * u
    implicitHeight: size

    Image {
        width: 216 * root.u
        height: root.size
        sourceSize.width: Math.ceil(width)
        sourceSize.height: Math.ceil(height)
        smooth: true
        source: Qt.resolvedUrl("../assets/logo/chair.svg")
    }

    Rectangle {
        x: (60 + 24) * root.u
        y: (160 - 115.43) * root.u
        width: 128 * root.u
        height: 91.43 * root.u
        radius: 20 * root.u
        color: Theme.accent
        antialiasing: true
        // Same pivot as in the SVG files: the corner of the chair (0, 0).
        transform: Rotation {
            origin.x: -24 * root.u
            origin.y: 115.43 * root.u
            angle: -17
        }
    }

    // Letters stand on the same line as the chair's feet.
    Image {
        id: name
        visible: root.wordmark
        x: (216 + 58) * root.u
        y: (209 - 4 - 11 - 177) * root.u
        width: 1279 * root.u
        height: 240 * root.u
        sourceSize.width: Math.ceil(width)
        sourceSize.height: Math.ceil(height)
        smooth: true
        source: Qt.resolvedUrl("../assets/logo/wordmark.svg")
    }
}
