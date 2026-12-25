import QtQuick
import Quickshell
import Quickshell.Wayland

// Sleep, restart, shut down, log out: a macOS alert on the same glass as the menus and the password window.
// ask("") offers all of them (power button held, ~/.local/bin/power-button); nothing is selected at first, so a
// stray Return does nothing. ask("Restart") etc. (bar menus, Spotlight) confirms one; Return says yes, like macOS.
Scope {
    id: d
    required property var shell
    required property var screen
    property bool visible: false
    property string what: ""
    property int sel: -1
    readonly property var acts: ({
        "Sleep": { icon: "\u{F0904}", cmd: "systemctl suspend" },
        "Shut Down": { icon: "\u{F0425}", ask: "Are you sure you want to shut down your computer now?", cmd: "systemctl poweroff" },
        "Restart": { icon: "\u{F0709}", ask: "Are you sure you want to restart your computer now?", cmd: "systemctl reboot" },
        "Log Out": { icon: "\u{F0343}", ask: "Are you sure you want to quit all applications and log out now?", cmd: "pkill -x dwl" } })
    readonly property var rows: what ? ["Cancel", what] : ["Sleep", "Restart", "Shut Down", "Log Out", "Cancel"]
    function ask(w) { what = acts[w] ? w : ""; sel = what ? 1 : -1; visible = true }
    function pick(i) {
        if (i < 0 || !visible) return;
        const n = rows[i], a = acts[n]; visible = false;
        if (a) shell.run(a.cmd + " || notify-send -a Power '" + n + " did not work' 'See: journalctl -b -u systemd-logind'") }
    function step(k) { sel = sel < 0 ? (k > 0 ? 0 : rows.length - 1) : (sel + k + rows.length) % rows.length }

    PanelWindow {   // the screen steps back a little; a click beside the alert cancels
        screen: d.screen; visible: d.visible
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore; color: Qt.rgba(0, 0, 0, 0.22)
        WlrLayershell.namespace: "macbar-shadow"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: d.visible = false }
    }
    Loader { active: d.visible; sourceComponent: GlassShadow { screen: d.screen; strength: 0.45
        bx: (d.screen.width - w.width) / 2; by: w.margins.top; bw: w.width; bh: w.height; boxes: [{ x: 0, y: 0, w: bw, h: bh, r: 26 }] } }
    PanelWindow {
        id: w
        property var look: Theme.look((screen.width - width) / 2, margins.top, width, height)
        screen: d.screen; visible: d.visible
        onVisibleChanged: if (visible) keys.forceActiveFocus()
        anchors.top: true
        margins.top: Math.round((screen.height - height) * 0.4)
        exclusionMode: ExclusionMode.Ignore; color: "transparent"
        implicitWidth: d.what ? 380 : 300; implicitHeight: 92 + txt.implicitHeight + 20 + btns.implicitHeight + 20
        WlrLayershell.namespace: "rofi"; WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        Item { id: keys; focus: true
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) d.visible = false;
                else if ([Qt.Key_Down, Qt.Key_Right, Qt.Key_Tab].includes(e.key)) d.step(1);
                else if ([Qt.Key_Up, Qt.Key_Left, Qt.Key_Backtab].includes(e.key)) d.step(-1);
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) d.pick(d.sel);
                else return;
                e.accepted = true } }
        GlassSlab { anchors.fill: parent; cornerR: 26; look: w.look }
        Rectangle { x: (parent.width - 56) / 2; y: 22; width: 56; height: 56; radius: 14
            gradient: Gradient { GradientStop { position: 0; color: Qt.lighter(Theme.deep, 1.25) } GradientStop { position: 1; color: Theme.deep } }
            Text { anchors.centerIn: parent; text: d.acts[d.what || "Shut Down"].icon; color: "white"; font.family: Theme.sym; font.pixelSize: 32 } }
        Column {
            id: txt; x: 28; y: 92; width: parent.width - 56; spacing: 5
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: w.look.ink; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold
                text: d.what ? d.acts[d.what].ask : "What do you want to do?" }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: w.look.dim; font.family: Theme.font; font.pixelSize: 12
                text: d.what ? "Unsaved work will be lost." : "Sleep keeps your applications open." }
        }
        Grid {
            id: btns; columns: d.what ? 2 : 1; spacing: d.what ? 10 : 8
            anchors { bottom: parent.bottom; bottomMargin: 20; horizontalCenter: parent.horizontalCenter }
            Repeater {
                model: d.rows
                delegate: Rectangle {
                    id: b
                    required property string modelData
                    required property int index
                    readonly property bool on: d.sel === index && (modelData !== "Cancel" || !d.what)
                    readonly property color tc: on ? "white" : w.look.ink
                    width: d.what ? 157 : 244; height: 34; radius: 17
                    color: on ? Theme.deep : bm.pressed ? w.look.press : w.look.track
                    border.width: d.sel === index && !on ? 2 : 0; border.color: Theme.accent
                    Behavior on color { ColorAnimation { duration: 120 } }
                    scale: bm.pressed ? 0.97 : 1
                    Behavior on scale { NumberAnimation { duration: 100 } }
                    Text { x: 14; anchors.verticalCenter: parent.verticalCenter; visible: !d.what && b.modelData !== "Cancel"
                        text: d.acts[b.modelData]?.icon ?? ""; color: b.tc; font.family: Theme.sym; font.pixelSize: 16 }
                    Text { anchors.centerIn: parent; text: b.modelData; color: b.tc; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold }
                    MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; onClicked: d.pick(b.index)
                        onEntered: if (!d.what) d.sel = b.index
                        onExited: if (!d.what && d.sel === b.index) d.sel = -1 }
                }
            }
        }
    }
}
