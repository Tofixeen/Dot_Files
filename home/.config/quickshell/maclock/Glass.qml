import QtQuick
import QtQuick.Effects

// A piece of clear glass over the wallpaper: what is behind it, blurred and a little brighter, with a lit rim.
// `shape` = an item whose outline is used instead of the rounded box (the digits of the clock).
Item {
    id: g
    property Item wall
    property Item shape: null
    property real radius: height / 2
    property real light: 0.16        // white in the glass
    property real shine: 0.10        // extra brightness of what shows through
    property point at: Qt.point(0, 0)    // where it is on the wallpaper
    ShaderEffectSource { id: behind; anchors.fill: parent; visible: false; sourceItem: g.wall; sourceRect: Qt.rect(g.at.x, g.at.y, g.width, g.height) }
    Rectangle { id: box; anchors.fill: parent; radius: g.radius; visible: false; layer.enabled: true }
    MultiEffect {
        anchors.fill: parent; source: behind; autoPaddingEnabled: false
        blurEnabled: true; blur: 1; blurMax: 40; brightness: g.shine; saturation: 0.25
        maskEnabled: true; maskSource: g.shape ?? box; maskThresholdMin: 0.5; maskSpreadAtMin: 1
    }
    Rectangle { visible: !g.shape; anchors.fill: parent; radius: g.radius; color: Qt.rgba(1, 1, 1, g.light) }
    ShaderEffect {
        visible: !g.shape; anchors.fill: parent
        property size size: Qt.size(width, height)
        property real radius: g.radius
        property real bezel: 6
        property real strength: 0.9
        property real inner: 1
        fragmentShader: Qt.resolvedUrl("shaders/rim.frag.qsb")
    }
}
