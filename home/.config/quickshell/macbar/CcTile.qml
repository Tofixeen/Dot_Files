import QtQuick

// Tahoe Control Center pill: glass capsule, round icon at the left, title + subtitle.
// The round icon toggles (onDot), the rest opens details (onLeft), like macOS.
Item {
    id: t
    property string glyph: ""
    property string title: ""
    property string sub: ""
    property bool on: false
    property var onLeft: null
    property var onRight: null
    property var onDot: null
    implicitHeight: 66
    GlassSlab { anchors.fill: parent; cornerR: height / 2; look: Theme.panel }
    Rectangle { anchors.fill: parent; radius: height / 2; color: Qt.rgba(1, 1, 1, ma.pressed ? 0.20 : ma.containsMouse ? 0.10 : 0) }
    Rectangle {
        id: dot; width: 44; height: 42; radius: 21; z: 1
        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
        color: t.on ? Theme.accent : Theme.panel.press
        gradient: t.on ? onG : null
        Gradient { id: onG; GradientStop { position: 0; color: Qt.lighter(Theme.deep, 1.1) } GradientStop { position: 1; color: Theme.deep } }
        Behavior on color { ColorAnimation { duration: 160 } }
        GlassSlab { anchors.fill: parent; cornerR: 21; tint: 0; sheen: 0.22; border: false; bezel: 9; rimStrength: 0.9 }
        Text { anchors.centerIn: parent; text: t.glyph; color: t.on ? "white" : Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 18 }
        scale: dm.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        MouseArea { id: dm; anchors.fill: parent; enabled: !!t.onDot; onClicked: t.onDot() }
    }
    Column {
        anchors { left: dot.right; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        Text { width: parent.width; elide: Text.ElideRight; text: t.title; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
        Text { width: parent.width; elide: Text.ElideRight; text: t.sub; visible: text !== ""; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Medium }
    }
    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => { const f = m.button === Qt.RightButton ? t.onRight : t.onLeft; if (f) f() }
    }
}
