import QtQuick
import QtQuick.Effects
import Quickshell

// What one screen shows while it is locked, after macOS Tahoe: the clear wallpaper, date and a tall glass clock
// at the top, picture, name and password at the bottom, status icons in the corner.
// Two programs use it: maclock (lock screen) and the login screen (/etc/greetd/macgreet, a copy made by
// "login-screen install"). `r` is the root of either; r.login tells which.
Item {
    id: f
    property var r
    property string wall       // the small copy; bigWall is used if that is missing
    property string bigWall
    readonly property string font: "Inter Variable"
    readonly property string sym: "Symbols Nerd Font"
    readonly property var loc: Qt.locale("en_US")
    // At rest only picture, name and a hint, as on a Mac; the field comes with the first key or click and goes
    // again when it has been empty for a while.
    readonly property bool typing: r.text !== "" || r.busy || r.asked
    property real shown: 1      // the login screen fades everything but the picture in and out

    Item {
        id: back; anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#1c1c1e" }
        // loaded before the first picture is shown: the lock screen must not fade in grey
        Image { id: img; anchors.fill: parent; source: f.wall; fillMode: Image.PreserveAspectCrop; sourceSize.width: f.width
            onStatusChanged: if (status === Image.Error && source != f.bigWall) source = f.bigWall }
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
        anchors { right: parent.right; rightMargin: 14 } height: 28; spacing: 14; opacity: f.shown
        Rectangle { visible: !f.r.login; anchors.verticalCenter: parent.verticalCenter; width: 24; height: 15; radius: 4; color: "#e6ffffff"
            Text { anchors.centerIn: parent; text: f.r.layout === "us" ? "US" : "AR"; color: "#1d1d1f"; font { family: f.font; pixelSize: 10; weight: Font.Bold } }
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: f.r.nextLayout() } }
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
    HoverHandler { onPointChanged: f.r.wake() }
    MouseArea { anchors.fill: parent; z: -1; onClicked: { f.r.wake(); f.r.ask(); input.forceActiveFocus() } }
    T { id: date; opacity: f.shown; anchors.horizontalCenter: parent.horizontalCenter; y: f.height * 0.085
        text: f.loc.toString(f.r.now, "ddd MMM d"); color: "#e0ffffff"; font.pixelSize: Math.round(f.height * 0.026) }
    component Digits: Text { color: "white"   // Inter, drawn taller: the shape of the Tahoe clock
        text: f.loc.toString(f.r.now, "h:mm AP").replace(/ .*/, "")
        font { family: f.font; pixelSize: Math.round(f.height * 0.15); weight: Font.DemiBold; letterSpacing: -f.height * 0.004; features: ({ "tnum": 1 }) }
        renderType: Text.CurveRendering
        transform: Scale { yScale: 1.22 }
    }
    Item {
        id: clock; opacity: f.shown; anchors.horizontalCenter: parent.horizontalCenter; y: date.y + date.height - f.height * 0.018
        width: d.width + 20; height: d.height * 1.22
        // drawn over itself: hides the seams where strokes of a digit overlap
        Item { id: digitsMask; anchors.fill: parent; visible: false; layer.enabled: true; Digits { id: d; x: 10 } Repeater { model: 3; Digits { x: 10 } } }
        ShaderEffectSource { id: under; anchors.fill: parent; visible: false; sourceItem: back; sourceRect: Qt.rect(clock.x, clock.y, clock.width, clock.height) }
        MultiEffect { id: haze; anchors.fill: parent; visible: false; layer.enabled: true; source: under; autoPaddingEnabled: false; blurEnabled: true; blur: 1; blurMax: 40; saturation: 0.3 }
        MultiEffect { anchors.fill: parent; source: digitsMask; colorization: 1; colorizationColor: "black"; blurEnabled: true; blur: 1; blurMax: 48; opacity: 0.20 }   // lifts it off a bright wallpaper
        ShaderEffect {
            anchors.fill: parent
            property var wall: haze
            property var mask: digitsMask
            property size px: Qt.size(1 / width, 1 / height)
            property real body: 0.74
            property real rim: 0.85
            fragmentShader: Qt.resolvedUrl("shaders/digits.frag.qsb")
        }
    }

    // ---------- what plays, what is new ----------
    Loader {   // not there at all without music
        id: media; active: !!f.r.player; opacity: f.shown
        x: Math.round((f.width - width) / 2); y: Math.round(who.y - height - (news.visible ? 62 : 26))
        sourceComponent: Media { player: f.r.player; font: f.font; sym: f.sym; wall: back; at: Qt.point(media.x, media.y) }
        onLoaded: come.restart()
        NumberAnimation { id: come; target: media.item; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutCubic }
    }
    Rectangle {   // only which programs, never the text: anybody can read this
        id: news; visible: f.r.news !== ""; anchors.horizontalCenter: parent.horizontalCenter; y: who.y - height - 20
        width: newsT.width + 26; height: 26; radius: 13; color: "#38ffffff"; border { width: 1; color: "#33ffffff" }
        T { id: newsT; anchors.centerIn: parent; text: f.r.news; textFormat: Text.PlainText; font.pixelSize: 12; font.weight: Font.Medium }
    }

    Row {
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 18; bottomMargin: 16 } opacity: f.shown; visible: opacity > 0
        PowerKey { icon: "\u{F04B2}"; label: "Sleep"; font: f.font; sym: f.sym; onTapped: f.r.power("suspend") }
        // not on the lock screen: open work must not be lost to somebody who walks by
        PowerKey { visible: f.r.login; icon: "\u{F0709}"; label: "Restart"; font: f.font; sym: f.sym; onTapped: f.r.power("reboot") }
        PowerKey { visible: f.r.login; icon: "\u{F0425}"; label: "Shut Down"; font: f.font; sym: f.sym; onTapped: f.r.power("poweroff") }
    }

    // ---------- who, and the password ----------
    Column {
        id: who; opacity: f.shown; anchors.horizontalCenter: parent.horizontalCenter; y: f.height - height - f.height * 0.055; spacing: 7
        Rectangle {
            id: pic; anchors.horizontalCenter: parent.horizontalCenter; width: 52; height: 52; radius: 26
            gradient: Gradient { GradientStop { position: 0; color: "#a9b0bd" } GradientStop { position: 1; color: "#6f7685" } }
            Text { visible: face.status !== Image.Ready; anchors.centerIn: parent; text: f.r.fullName.charAt(0).toUpperCase()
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
            T { anchors.centerIn: parent; text: "Enter Password"; color: "#d9ffffff"; font.weight: Font.Medium; font.pixelSize: 12
                opacity: f.typing ? 0 : 1; Behavior on opacity { NumberAnimation { duration: 180 } } }
            Item {
                id: field; anchors.fill: parent; opacity: f.typing ? 1 : 0; visible: opacity > 0; scale: 0.94 + 0.06 * opacity
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Glass { anchors.fill: parent; wall: back; light: 0.2; at: Qt.point(who.x + box.x, who.y + box.y) }
                T { visible: input.text === "" && !f.r.busy; x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Enter Password"; color: "#99ffffff"; font.weight: Font.Medium; font.pixelSize: 12 }
                Spinner { on: f.r.busy; anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter } }
            }
            TextInput {
                id: input; focus: true; clip: true
                anchors { fill: parent; leftMargin: 14; rightMargin: 32 } verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password; passwordCharacter: "●"; passwordMaskDelay: 0; cursorVisible: false; cursorDelegate: Item {}
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                color: "white"; font { family: f.font; pixelSize: 11; letterSpacing: 2 }
                readOnly: f.r.busy
                Keys.onPressed: e => {
                    f.r.wake();
                    // the space bar that wakes the screen is not part of the password
                    if (e.key === Qt.Key_Space && input.text === "" && (f.r.woke || e.isAutoRepeat)) e.accepted = true;
                    f.r.ask();
                }
                onTextEdited: { f.r.text = text; f.r.note = "" }
                Connections { target: f.r; function onTextChanged() { if (input.text !== f.r.text) input.text = f.r.text } }
                Keys.onReturnPressed: f.r.wake() || f.r.enter(); Keys.onEnterPressed: f.r.wake() || f.r.enter()
                Keys.onEscapePressed: e => { if (e.isAutoRepeat || f.r.wake()) return; if (f.r.text === "" && !f.r.busy) f.r.dark(); f.r.text = ""; f.r.asked = false }   // empty: screen off, as on a Mac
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
