pragma Singleton
import QtQuick
import Quickshell

// Colors, fonts and sizes. Every dimension derives from `unit`, which follows
// the window height (8 logical px at 1080). Fonts also follow theme.fontScale.
Singleton {
    id: root

    property real windowHeight: 1080
    readonly property real unit: Math.max(4, windowHeight / 135)
    readonly property real fontScale: Number(Config.theme.fontScale) || 1.0

    // Colors
    readonly property color background: Config.theme.background
    readonly property color surface: Config.theme.surface
    readonly property color surfaceHigh: Config.theme.surfaceHigh
    readonly property color accent: Config.theme.accent
    readonly property color accentSoft: Qt.rgba(accent.r, accent.g, accent.b, 0.18)
    readonly property color text: Config.theme.text
    readonly property color textDim: Config.theme.textDim
    readonly property color danger: Config.theme.danger
    readonly property color scrim: Qt.rgba(0, 0, 0, 0.6)

    // Fonts
    readonly property string fontFamily: Config.theme.fontFamily
    readonly property string monoFamily: Config.theme.monoFamily
    readonly property real fontSmall: Math.round(unit * 3 * fontScale)     // 24
    readonly property real fontNormal: Math.round(unit * 4 * fontScale)    // 32
    readonly property real fontLarge: Math.round(unit * 5.5 * fontScale)   // 44
    readonly property real fontHuge: Math.round(unit * 8 * fontScale)      // 64

    // Geometry
    readonly property real spacing: unit * 3
    readonly property real margin: unit * 6
    readonly property real radius: unit * 2
    readonly property real border: Math.max(3, Math.round(unit * 0.6))
    readonly property real tileWidth: unit * 42
    readonly property real tileHeight: unit * 30
    readonly property real tileIcon: unit * 12
    readonly property real cornerIcon: Math.max(48, unit * 8)
    readonly property real rowHeight: Math.round(fontNormal * 1.7)

    readonly property int animMs: 120
}
