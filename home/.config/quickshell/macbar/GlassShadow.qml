import QtQuick
import Quickshell
import Quickshell.Wayland

// Drop shadows for glass panels, in a window of their own below them: dwl blurs whatever a glass window
// draws on, so a shadow inside that window would get a blurred halo. Clicks go through.
PanelWindow {
    id: g
    property var boxes: []              // [{ x, y, w, h, r }] relative to bx, by
    property real bx: 0                 // screen position
    property real by: 0
    property real bw: 0
    property real bh: 0
    property real strength: 0.34
    property bool open: true
    readonly property int spread: 30
    visible: open
    anchors { top: true; left: true }
    margins { left: Math.round(bx) - spread; top: Math.round(by) - spread }
    implicitWidth: bw + 2 * spread; implicitHeight: bh + 2 * spread
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "macbar-shadow"; WlrLayershell.layer: WlrLayer.Top   // glass panels are in Overlay
    Item {   // not animated here: dwl fades this window together with the glass (fadelayer in its config.h)
        anchors.fill: parent
        Repeater {
            model: g.boxes.length
            ShaderEffect {
                required property int index
                readonly property var b: g.boxes[index] ?? ({ x: 0, y: 0, w: 1, h: 1, r: 1 })
                x: b.x; y: b.y; width: b.w + 2 * spread; height: b.h + 2 * spread
                property size size: Qt.size(width, height)
                property real spread: g.spread
                property real drop: 8
                property real radius: b.r
                property real strength: g.strength
                fragmentShader: Qt.resolvedUrl("shaders/shadow.frag.qsb")
            }
        }
    }
}
