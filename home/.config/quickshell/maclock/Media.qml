import QtQuick
import QtQuick.Effects

// What is playing, with its buttons, as on the Mac lock screen. It has no progress bar on purpose:
// that would redraw the whole time. It only changes with the track or a click.
Item {
    id: m
    property var player
    property string font
    property string sym
    property Item wall
    property point at           // where it is on the wallpaper
    readonly property string art: player?.trackArtUrl ?? ""
    width: 300; height: 62
    Glass { anchors.fill: parent; radius: 18; wall: m.wall; light: 0.14; at: m.at }
    Rectangle {
        id: cover; x: 9; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 9; color: "#40ffffff"
        Text { visible: img.status !== Image.Ready; anchors.centerIn: parent; text: "\u{F075A}"; color: "white"; font { family: m.sym; pixelSize: 21 } }
        Image { id: img; anchors.fill: parent; visible: false; source: m.art; asynchronous: true; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(88, 88) }
        Rectangle { id: mask; anchors.fill: parent; radius: 9; visible: false; layer.enabled: true }
        MultiEffect { visible: img.status === Image.Ready; anchors.fill: parent; source: img; maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
    }
    Column {
        anchors { left: cover.right; leftMargin: 10; right: keys.left; rightMargin: 6; verticalCenter: parent.verticalCenter } spacing: 2
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: m.player?.trackTitle || "Playing"; color: "white"; font { family: m.font; pixelSize: 13; weight: Font.DemiBold } }
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; visible: text !== ""; text: m.player?.trackArtist ?? ""; color: "#c8ffffff"; font { family: m.font; pixelSize: 11; weight: Font.Medium } }
    }
    component Key: Item {
        id: k
        property string icon
        property bool on: true
        signal tapped()
        width: 28; height: 34; opacity: on ? 1 : 0.35; scale: a.pressed ? 0.86 : 1
        Behavior on scale { NumberAnimation { duration: 110 } }
        Text { anchors.centerIn: parent; text: k.icon; color: "white"; font { family: m.sym; pixelSize: 21 } }
        MouseArea { id: a; anchors.fill: parent; enabled: k.on; onClicked: k.tapped() }
    }
    Row {
        id: keys; anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
        Key { icon: "\u{F04AE}"; on: m.player?.canGoPrevious ?? false; onTapped: m.player.previous() }
        Key { icon: m.player?.isPlaying ? "\u{F03E4}" : "\u{F040A}"; on: m.player?.canTogglePlaying ?? false; onTapped: m.player.togglePlaying() }
        Key { icon: "\u{F04AD}"; on: m.player?.canGoNext ?? false; onTapped: m.player.next() }
    }
}
