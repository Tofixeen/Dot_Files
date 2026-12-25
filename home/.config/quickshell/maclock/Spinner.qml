import QtQuick

// The macOS wait wheel: eight spokes, one step every 90 ms, and only while it is seen.
Item {
    id: s
    property bool on: false
    property int step: 0
    width: 14; height: 14; visible: on
    Timer { running: s.on; interval: 90; repeat: true; onTriggered: s.step = (s.step + 1) % 8 }
    Repeater {
        model: 8
        Rectangle {
            required property int index
            x: 6.2; y: 0.4; width: 1.7; height: 4.2; radius: 0.85; color: "white"; antialiasing: true
            opacity: 1 - 0.105 * ((s.step - index + 8) % 8)
            transform: Rotation { origin { x: 0.85; y: 6.6 } angle: index * 45 }
        }
    }
}
