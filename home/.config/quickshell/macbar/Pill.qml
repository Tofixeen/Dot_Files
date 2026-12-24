import QtQuick

// Small glass capsule button: optional icon (on a coloured dot) and a label.
Item {
    id: p
    property string glyph: ""
    property string text: ""
    property color dot: "transparent"
    signal clicked()
    implicitWidth: r.implicitWidth + 28; implicitHeight: 32
    GlassSlab { anchors.fill: parent; cornerR: 16; look: Theme.panel }
    Rectangle { anchors.fill: parent; radius: 16; color: Qt.rgba(1, 1, 1, ma.pressed ? 0.20 : ma.containsMouse ? 0.10 : 0) }
    Row {
        id: r; anchors.centerIn: parent; spacing: 7
        Rectangle { visible: p.glyph !== ""; width: 20; height: 20; radius: 10; color: p.dot; anchors.verticalCenter: parent.verticalCenter
            Text { anchors.centerIn: parent; text: p.glyph; color: p.dot.a > 0 ? "white" : Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 14 } }
        Text { anchors.verticalCenter: parent.verticalCenter; text: p.text; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: p.clicked() }
}
