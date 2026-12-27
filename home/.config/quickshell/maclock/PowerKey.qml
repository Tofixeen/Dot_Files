import QtQuick

// One round button at the bottom right: Sleep, Restart, Shut Down.
Item {
    id: p
    property string icon
    property string label
    property string font
    property string sym
    signal tapped()
    width: 62; height: 58
    Rectangle {
        id: disc; anchors.horizontalCenter: parent.horizontalCenter; width: 34; height: 34; radius: 17
        color: a.pressed ? "#73ffffff" : a.containsMouse ? "#59ffffff" : "#33ffffff"; border { width: 1; color: "#40ffffff" }
        Behavior on color { ColorAnimation { duration: 140 } }
        Text { anchors.centerIn: parent; text: p.icon; color: "white"; font { family: p.sym; pixelSize: 18 } }
    }
    Text { anchors { horizontalCenter: parent.horizontalCenter; top: disc.bottom; topMargin: 5 } text: p.label; color: "white"; font { family: p.font; pixelSize: 11; weight: Font.Medium } }
    MouseArea { id: a; anchors.fill: parent; hoverEnabled: true; onClicked: p.tapped() }
}
