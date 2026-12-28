import QtQuick

// macOS Tahoe slider, after MacShell's: thin 4 px track, glyph at the left end, the knob (a rounded
// pill) appears on hover and grows a little while held. value 0..max;
// with a max over 100 a small mark shows where 100 is, and the knob catches there.
Item {
    id: s
    property color ink: Theme.panel.ink
    property real value: 0
    property real max: 100
    property string glyph: ""
    property string glyphRight: ""
    property bool knobAlways: false
    signal moved(real v)
    implicitHeight: 28
    readonly property real trackX: glyph !== "" ? 26 : 8
    readonly property real trackW: width - trackX - (glyphRight !== "" ? 26 : 8)
    readonly property real hoverT: knobAlways || ma.containsMouse || ma.pressed ? 1 : 0
    property real shownHover: hoverT
    Behavior on shownHover { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    property real pressT: ma.pressed ? 1 : 0
    Behavior on pressT { SpringAnimation { spring: 4; damping: 0.35 } }
    Text { x: 6; anchors.verticalCenter: parent.verticalCenter; text: s.glyph; color: s.ink; font.family: Theme.sym; font.pixelSize: 14 }
    Text { anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } text: s.glyphRight; color: s.ink; font.family: Theme.sym; font.pixelSize: 14 }
    Rectangle { x: s.trackX; width: s.trackW; height: 4; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: Qt.rgba(s.ink.r, s.ink.g, s.ink.b, 0.20) }
    Rectangle { x: s.trackX; width: Math.max(0, Math.min(1, s.value / s.max)) * s.trackW; height: 4; radius: 2
        anchors.verticalCenter: parent.verticalCenter; color: s.ink
        Behavior on width { enabled: !ma.pressed; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } } }
    Rectangle { visible: s.max > 100; x: s.trackX + 100 / s.max * s.trackW - 1; width: 2; height: 9; radius: 1; anchors.verticalCenter: parent.verticalCenter; color: Qt.rgba(s.ink.r, s.ink.g, s.ink.b, 0.55) }
    Rectangle {
        id: knob
        width: 21 + 6 * s.pressT; height: 14 + 3 * s.pressT; radius: Math.min(height / 2, 8 + 3 * s.pressT)
        x: s.trackX + Math.max(0, Math.min(1, s.value / s.max)) * s.trackW - width / 2
        anchors.verticalCenter: parent.verticalCenter
        opacity: Math.min(1, s.shownHover * 1.6); scale: 0.5 + 0.5 * s.shownHover; visible: s.shownHover > 0.01
        color: "white"
        Rectangle { anchors.fill: parent; radius: parent.radius
            gradient: Gradient { GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.5) } GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0) } } }
        border.color: Qt.rgba(0, 0, 0, 0.18)
    }
    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true; preventStealing: true
        function at(mx) { const v = Math.max(0, Math.min(s.max, (mx - s.trackX) / s.trackW * s.max)); s.moved(s.max > 100 && Math.abs(v - 100) < 4 ? 100 : v) }
        onPressed: m => at(m.x); onPositionChanged: m => { if (pressed) at(m.x) }
        onWheel: w => s.moved(Math.max(0, Math.min(s.max, s.value + (w.angleDelta.y > 0 ? 5 : -5))))
    }
}
