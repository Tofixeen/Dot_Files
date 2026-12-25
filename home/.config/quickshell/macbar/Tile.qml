import QtQuick

// The purple block macOS puts behind a menu extra that is in use (screen sharing, windows).
Rectangle {
    property string glyph
    property bool on: true
    width: on ? 30 : t.implicitWidth; height: 22; radius: 5
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    color: on ? "#5b52e0" : "transparent"
    Behavior on color { ColorAnimation { duration: 200 } }
    Text { id: t; anchors.centerIn: parent; text: parent.glyph; color: parent.on ? "white" : Theme.fg; font.family: Theme.sym; font.pixelSize: 16 }
}
