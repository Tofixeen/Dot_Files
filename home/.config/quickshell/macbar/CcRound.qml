import QtQuick

// Tahoe Control Center round button: a glass circle with a glyph; filled with the accent when on.
Item {
    id: r
    property string glyph: ""
    property string label: ""         // shown inside instead of a glyph (e.g. "US")
    property bool on: false
    property string tip: ""
    property var onLeft: null
    property var onRight: null
    implicitWidth: 68; implicitHeight: 68   // one Control Center grid cell
    GlassSlab { anchors.fill: parent; cornerR: width / 2; look: Theme.panel; visible: !r.on }
    Rectangle {
        anchors.fill: parent; radius: width / 2; visible: r.on
        gradient: Gradient { GradientStop { position: 0; color: Qt.lighter(Theme.deep, 1.1) } GradientStop { position: 1; color: Theme.deep } }
        GlassSlab { anchors.fill: parent; cornerR: width / 2; tint: 0; sheen: 0.25; border: false; bezel: 12; rimStrength: 1 }
    }
    Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.rgba(1, 1, 1, ma.pressed ? 0.25 : ma.containsMouse ? 0.12 : 0) }
    Text { anchors.centerIn: parent; visible: r.label === ""; text: r.glyph; color: r.on ? "white" : Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 22 }
    Text { anchors.centerIn: parent; visible: r.label !== ""; text: r.label; color: r.on ? "white" : Theme.panel.ink; font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold }
    scale: ma.pressed ? 0.94 : 1
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => { const f = m.button === Qt.RightButton ? r.onRight : r.onLeft; if (f) f() }
    }
}
