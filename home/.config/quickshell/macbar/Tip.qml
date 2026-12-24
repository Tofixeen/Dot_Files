import QtQuick
import Quickshell

// Hover tooltip; understands the pango markup the status scripts print.
PopupWindow {
    id: tip
    property var bar
    property string text: ""
    readonly property var look: Theme.look(anchor.rect.x, 32, implicitWidth, implicitHeight)
    property real cx: 0                 // centre of the hovered item; the tip stays centred when its text changes
    function conv(t) {
        return t.replace(/&(?!amp;|lt;|gt;|quot;|#)/g, "&amp;")
                .replace(/<span\s+color=(['"])(.*?)\1\s*>/g, '<font color="$2">')
                .replace(/<\/span>/g, "</font>").replace(/\n/g, "<br>")
                .replace(/  /g, " &nbsp;");
    }
    function show(item, t) {
        if (!t) return;
        text = Qt.binding(() => item.tip !== undefined && item.tip !== "" ? item.tip : t);   // live: watts update while hovering
        cx = item.mapToItem(null, item.width / 2, 0).x;
        delay.restart();
    }
    function hide() { delay.stop(); visible = false }
    anchor.window: bar
    anchor.rect.x: Math.max(4, Math.min(bar.width - implicitWidth - 4, cx - implicitWidth / 2))
    anchor.rect.y: bar.height + 4
    implicitWidth: body.implicitWidth + 22
    implicitHeight: body.implicitHeight + 14
    color: "transparent"
    visible: false
    Timer { id: delay; interval: 350; onTriggered: tip.visible = true }
    Rectangle {
        anchors.fill: parent; radius: 10; color: "transparent"
        GlassSlab { anchors.fill: parent; cornerR: 10; look: tip.look; bezel: 5 }
        Text {
            id: body; anchors.centerIn: parent
            textFormat: Text.RichText; text: tip.conv(tip.text)
            color: tip.look.ink; font.pixelSize: 12
            font.family: /\[[ |]+\]/.test(tip.text) ? "JetBrainsMono Nerd Font" : Theme.font
        }
    }
}
