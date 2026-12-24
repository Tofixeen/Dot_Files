import QtQuick
import QtQuick.Effects
import Quickshell

// What one screen shows while it is locked, after macOS Tahoe: the clear wallpaper, date and a tall glass clock
// at the top, picture, name and password at the bottom, status icons in the corner.
Item {
    id: f
    property var r
    property string wall       // the small copy; bigWall is used if that is missing
    property string bigWall
    readonly property string font: "Inter Variable"
    readonly property string sym: "Symbols Nerd Font"
    readonly property var loc: Qt.locale("en_US")
    readonly property bool typing: input.text !== "" || r.busy

    Item {
        id: back; anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#1c1c1e" }
        Image { id: img; anchors.fill: parent; source: f.wall; fillMode: Image.PreserveAspectCrop; sourceSize.width: f.width; asynchronous: true
            onStatusChanged: if (status === Image.Error && source != f.bigWall) source = f.bigWall
            opacity: status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 250 } } }
        Rectangle {   // only a breath of shade where text stands
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#38000000" }
                GradientStop { position: 0.35; color: "#00000000" }
                GradientStop { position: 0.72; color: "#00000000" }
                GradientStop { position: 1; color: "#4d000000" }
            }
        }
    }

    component T: Text { color: "white"; font.family: f.font; font.pixelSize: 13; font.weight: Font.DemiBold }

    Row {   // like the right end of the menu bar
        anchors { right: parent.right; rightMargin: 14 } height: 28; spacing: 14
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 24; height: 15; radius: 4; color: "#e6ffffff"
            Text { anchors.centerIn: parent; text: f.r.layout === "us" ? "US" : "AR"; color: "#1d1d1f"; font { family: f.font; pixelSize: 10; weight: Font.Bold } } }
        Text { anchors.verticalCenter: parent.verticalCenter; text: f.r.online ? "\u{F05A9}" : "\u{F05AA}"; color: "white"; font { family: f.sym; pixelSize: 16 } }
        Row {
            visible: f.r.batt !== ""; anchors.verticalCenter: parent.verticalCenter; spacing: 6
            T { anchors.verticalCenter: parent.verticalCenter; text: f.r.batt + "%"; font.weight: Font.Medium }
            Item {
                width: 27; height: 12; anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 24; height: 12; radius: 4; color: "transparent"; border { width: 1; color: "#99ffffff" } }
                Rectangle { x: 25; y: 4; width: 2; height: 4; radius: 1; color: "#99ffffff" }
                Rectangle { x: 2; y: 2; height: 8; radius: 2; width: Math.max(2, 20 * (+f.r.batt || 0) / 100)
                    color: f.r.charging ? "#30d158" : +f.r.batt <= 20 ? "#ff453a" : "white" }
                Text { visible: f.r.charging; x: 12 - width / 2; anchors.verticalCenter: parent.verticalCenter; text: "\u{F140B}"; color: "white"; font { family: f.sym; pixelSize: 11 } }
            }
        }
    }

    // ---------- date and clock ----------
    T { id: date; anchors.horizontalCenter: parent.horizontalCenter; y: f.height * 0.085
        text: f.loc.toString(f.r.now, "ddd MMM d"); color: "#e0ffffff"; font.pixelSize: Math.round(f.height * 0.026) }
    component Digits: Text { color: "white"; // Inter, drawn taller: the shape of the Tahoe clock
        text: f.loc.toString(f.r.now, "h:mm AP").replace(/ .*/, "")
        font { family: f.font; pixelSize: Math.round(f.height * 0.135); weight: Font.DemiBold; letterSpacing: -f.height * 0.004; features: ({ "tnum": 1 }) }
        renderType: Text.CurveRendering
        transform: Scale { yScale: 1.32 }
    }
    Item {
        id: clock; anchors.horizontalCenter: parent.horizontalCenter; y: date.y + date.height - f.height * 0.012
        width: d.width + 20; height: d.height * 1.32
        Item { id: mask; anchors.fill: parent; visible: false; layer.enabled: true; Digits { id: d; x: 10 } Repeater { model: 3; Digits { x: 10 } } }
        Item { id: soft; anchors.fill: parent; visible: false; layer.enabled: true; Digits { x: 10; color: "black" } }
        MultiEffect { anchors.fill: parent; source: soft; blurEnabled: true; blur: 0.6; blurMax: 32; opacity: 0.22 }   // lifts it off a bright wallpaper
        Glass { anchors.fill: parent; wall: back; shape: mask; shine: 0.22; at: Qt.point(clock.x, clock.y) }
        Item { anchors.fill: parent; opacity: 0.55; layer.enabled: true; Repeater { model: 4; Digits { x: 10 } } }   // one layer, drawn over itself: hides the seams where strokes of a digit overlap
    }

    // ---------- who, and the password ----------
    Column {
        id: who; anchors.horizontalCenter: parent.horizontalCenter; y: f.height - height - f.height * 0.055; spacing: 7
        Rectangle {
            id: pic; anchors.horizontalCenter: parent.horizontalCenter; width: 52; height: 52; radius: 26
            gradient: Gradient { GradientStop { position: 0; color: "#a9b0bd" } GradientStop { position: 1; color: "#6f7685" } }
            Text { visible: face.status !== Image.Ready; anchors.centerIn: parent; text: (Quickshell.env("USER") || "?").charAt(0).toUpperCase()
                color: "white"; font { family: f.font; pixelSize: 25; weight: Font.DemiBold } }
            Image { id: face; // ~/.face, if there is one
                anchors.fill: parent; visible: false; source: "file://" + f.r.home + "/.face"; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(104, 104); asynchronous: true }
            Rectangle { id: round; anchors.fill: parent; radius: 26; visible: false; layer.enabled: true }
            MultiEffect { visible: face.status === Image.Ready; anchors.fill: parent; source: face; maskEnabled: true; maskSource: round; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
        }
        T { anchors.horizontalCenter: parent.horizontalCenter; text: f.r.fullName }
        Item {
            id: box; anchors.horizontalCenter: parent.horizontalCenter; width: 184; height: 30
            transform: Translate { id: sh }
            SequentialAnimation { id: shake
                NumberAnimation { target: sh; property: "x"; to: -12; duration: 50 }
                NumberAnimation { target: sh; property: "x"; to: 11; duration: 80 }
                NumberAnimation { target: sh; property: "x"; to: -7; duration: 70 }
                NumberAnimation { target: sh; property: "x"; to: 0; duration: 60 } }
            Connections { target: f.r; function onWrong() { shake.restart() } }
            Glass { anchors.fill: parent; wall: back; light: 0.2; at: Qt.point(who.x + box.x, who.y + box.y) }
            T { visible: input.text === ""; anchors.centerIn: parent; text: f.r.busy ? "Checking…" : "Enter Password"; color: "#ccffffff"; font.weight: Font.Medium; font.pixelSize: 12 }
            TextInput {
                id: input; focus: true; clip: true
                anchors { fill: parent; leftMargin: 14; rightMargin: 32 } verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password; passwordCharacter: "●"; passwordMaskDelay: 0; cursorVisible: false; cursorDelegate: Item {}
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                color: "white"; font { family: f.font; pixelSize: 11; letterSpacing: 2 }
                readOnly: f.r.busy
                onTextEdited: { f.r.text = text; f.r.note = "" }
                Connections { target: f.r; function onTextChanged() { if (input.text !== f.r.text) input.text = f.r.text } }
                Keys.onReturnPressed: f.r.enter(); Keys.onEnterPressed: f.r.enter()
                Keys.onEscapePressed: f.r.text = ""
                Component.onCompleted: forceActiveFocus()
            }
            Rectangle {
                visible: input.text !== "" && !f.r.busy; width: 20; height: 20; radius: 10; color: "#66ffffff"
                anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                Text { anchors.centerIn: parent; text: "\u{F0054}"; color: "white"; font { family: f.sym; pixelSize: 13 } }
                MouseArea { anchors.fill: parent; onClicked: f.r.enter() }
            }
        }
        T { anchors.horizontalCenter: parent.horizontalCenter; text: f.r.note || " "; font.pixelSize: 11; font.weight: Font.Medium }
    }
}
