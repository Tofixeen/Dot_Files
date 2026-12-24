import QtQuick
import Quickshell
import Quickshell.Wayland

// The password window of macOS. ask({ icon, title, text, fields: [{ name, secret, min }], ok, accept(values), cancel() })
// Then: fail("why") shakes it and lets the user try again, done() closes it. No fields: a message with one button.
PanelWindow {
    id: d
    property var req: null
    property bool busy: false
    property string error: ""
    readonly property var fields: req?.fields ?? []
    property var look: Theme.look(screen.width / 2 - 190, screen.height * 0.24, 380, 260)
    function ask(r) { busy = false; error = ""; reveal = false; req = r; visible = true; Qt.callLater(first) }
    function first() { const f = rep.itemAt(0); if (f) { f.clear(); f.focusIt() } else keys.forceActiveFocus() }
    function fail(why) { busy = false; error = why; shake.restart(); const f = rep.itemAt(rep.count - 1); if (f) f.focusIt() }
    function done() { if (!visible) return; visible = false; req = null; for (let i = 0; i < rep.count; i++) rep.itemAt(i)?.clear() }
    function cancel() { const r = req; done(); if (r?.cancel) r.cancel() }
    function values() { const a = []; for (let i = 0; i < rep.count; i++) a.push(rep.itemAt(i).text); return a }
    property int rev: 0
    readonly property bool ready: { rev; if (busy) return false; for (let i = 0; i < fields.length; i++) if ((rep.itemAt(i)?.text.length ?? 0) < (fields[i].min ?? 1)) return false; return true }
    function submit() { if (!ready) return; const r = req; if (!fields.length) { done(); if (r.accept) r.accept([]); return } error = ""; busy = true; r.accept(values()) }
    property bool reveal: false

    visible: false
    anchors.top: true
    margins.top: Math.round(screen.height * 0.24)
    exclusionMode: ExclusionMode.Ignore; color: "transparent"
    implicitWidth: 380; implicitHeight: 128 + txt.implicitHeight + fields.length * 40 + (secret ? 26 : 0) + 58
    readonly property bool secret: fields.some(f => f.secret)
    WlrLayershell.namespace: "rofi"; WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    Loader { active: d.visible; sourceComponent: GlassShadow { screen: d.screen; strength: 0.45
        bx: (d.screen.width - d.width) / 2; by: d.margins.top; bw: d.width; bh: d.height; boxes: [{ x: 0, y: 0, w: bw, h: bh, r: 26 }] } }
    Item { id: keys; focus: true; Keys.onPressed: e => { if (e.key === Qt.Key_Escape) d.cancel(); else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) d.submit() } }
    Item {
        id: box; width: parent.width; height: parent.height
        SequentialAnimation { id: shake   // the "no" of the macOS login window
            NumberAnimation { target: inner; property: "x"; to: -9; duration: 50 }
            NumberAnimation { target: inner; property: "x"; to: 8; duration: 70 }
            NumberAnimation { target: inner; property: "x"; to: -5; duration: 70 }
            NumberAnimation { target: inner; property: "x"; to: 0; duration: 80; easing.type: Easing.OutCubic } }
        GlassSlab { anchors.fill: parent; cornerR: 26; look: d.look }
        Item {
            id: inner; width: parent.width; height: parent.height
            Rectangle { x: (parent.width - 56) / 2; y: 22; width: 56; height: 56; radius: 14
                gradient: Gradient { GradientStop { position: 0; color: Qt.lighter(Theme.deep, 1.25) } GradientStop { position: 1; color: Theme.deep } }
                Text { anchors.centerIn: parent; text: d.req?.icon ?? "\u{F033E}"; color: "white"; font.family: Theme.sym; font.pixelSize: 32 } }
            Column {
                x: 28; y: 92; width: parent.width - 56; spacing: 6
                Column { id: txt; width: parent.width; spacing: 5
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: d.req?.title ?? ""; textFormat: Text.PlainText; color: d.look.ink; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; visible: text !== ""; textFormat: Text.PlainText
                        text: d.error || (d.req?.text ?? ""); color: d.error ? (d.look.bright ? Theme.inkRed : "#ff8a80") : d.look.dim; font.family: Theme.font; font.pixelSize: 12 } }
                Item { width: 1; height: 4 }
                Repeater {
                    id: rep; model: d.fields
                    delegate: Rectangle {
                        id: f
                        required property var modelData
                        required property int index
                        property alias text: ti.text
                        function clear() { ti.text = "" }
                        function focusIt() { ti.forceActiveFocus(); ti.selectAll() }
                        width: parent.width; height: 34; radius: 10; color: d.look.field
                        border.width: ti.activeFocus ? 2 : 1; border.color: ti.activeFocus ? Theme.accent : d.look.line
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                        TextInput {
                            id: ti; anchors { fill: parent; leftMargin: 12; rightMargin: 12 } verticalAlignment: TextInput.AlignVCenter
                            clip: true; selectByMouse: true; color: d.look.ink; selectionColor: Theme.accent; font.family: Theme.font; font.pixelSize: 14; enabled: !d.busy
                            echoMode: f.modelData.secret && !d.reveal ? TextInput.Password : TextInput.Normal; passwordCharacter: "•"; inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                            onTextChanged: d.rev++
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !ti.text; text: f.modelData.name; color: d.look.dim; font: ti.font }
                            Keys.onPressed: e => {
                                if (e.key === Qt.Key_Escape) d.cancel();
                                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (f.index < rep.count - 1) rep.itemAt(f.index + 1).focusIt(); else d.submit() }
                                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) rep.itemAt((f.index + (e.key === Qt.Key_Tab ? 1 : rep.count - 1)) % rep.count).focusIt();
                                else return;
                                e.accepted = true }
                        }
                    }
                }
                Item { visible: d.secret; width: parent.width; height: 20
                    Rectangle { id: cb; y: 3; width: 15; height: 15; radius: 4; color: d.reveal ? Theme.deep : d.look.field; border.color: d.look.line
                        Text { anchors.centerIn: parent; visible: d.reveal; text: "✓"; color: "white"; font.pixelSize: 11; font.bold: true } }
                    Text { x: 22; anchors.verticalCenter: cb.verticalCenter; text: "Show password"; color: d.look.ink; font.family: Theme.font; font.pixelSize: 12 }
                    MouseArea { anchors.fill: parent; onClicked: d.reveal = !d.reveal } }
            }
            Row {
                anchors { bottom: parent.bottom; bottomMargin: 20; horizontalCenter: parent.horizontalCenter } spacing: 10
                Repeater {
                    model: d.fields.length ? 2 : 1
                    delegate: Rectangle {
                        required property int index
                        readonly property bool main: index === (d.fields.length ? 1 : 0)
                        width: d.fields.length ? 157 : 324; height: 34; radius: 17
                        color: main ? Theme.deep : bm.pressed ? d.look.press : d.look.track; opacity: main && !d.ready ? 0.5 : 1
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        scale: bm.pressed ? 0.97 : 1
                        Behavior on scale { NumberAnimation { duration: 100 } }
                        Text { anchors.centerIn: parent; text: !main ? "Cancel" : d.busy ? "Joining…".replace("Joining", d.req?.doing ?? "Checking") : d.req?.ok ?? "OK"; color: main ? "white" : d.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold }
                        MouseArea { id: bm; anchors.fill: parent; onClicked: main ? d.submit() : d.cancel() }
                    }
                }
            }
        }
    }
}
