import QtQuick

// Control Center slider module: title, then the slider between two icons.
// The title and the right icon open the options (onOpen), like the output button in macOS.
Item {
    id: sl
    property string title: ""
    property string glyph: ""
    property string glyphRight: ""
    property real value: 0          // 0..100
    property var onOpen: null
    signal moved(real v)
    GlassSlab { anchors.fill: parent; cornerR: 26; look: Theme.panel }
    Rectangle { anchors.fill: parent; radius: 26; color: Qt.rgba(1, 1, 1, om.containsMouse ? 0.06 : 0) }
    MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: sl.onOpen() }
    Text { x: 18; y: 10; text: sl.title; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
    MacSlider {
        x: 12; y: 29; width: parent.width - 24 - 26; height: 28
        value: sl.value; glyph: sl.glyph; knobAlways: true; onMoved: v => sl.moved(v)
    }
    Text { anchors { right: parent.right; rightMargin: 16 } y: 29; height: 28; verticalAlignment: Text.AlignVCenter
        text: sl.glyphRight; color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 16 }
}
