import QtQuick
import Quickshell
import Quickshell.Wayland

// The windows of an app, above its Dock icon while the pointer rests on it: click one to bring exactly that
// window back. Minimised ones come first and have a ◆. It stays while the pointer is on it.
PanelWindow {
    id: p
    property var dock
    property string key: ""
    property real cx: 0
    property bool open: false
    readonly property bool hovered: hov.hovered
    readonly property var list: { const l = key ? (dock.wins[key] ?? []) : []; return l.filter(t => t.minimized).concat(l.filter(t => !t.minimized)) }
    onListChanged: if (open && !list.length) open = false
    readonly property int rowH: 32
    property var look: Theme.look(margins.left, screen.height - margins.bottom - height, width, height)
    visible: open
    anchors { left: true; bottom: true }
    readonly property real off: dock.gap + dock.pad + 6 + dock.icon * dock.zoom   // beyond the grown icon
    margins { left: Math.round(dock.pos === "left" ? off : dock.pos === "right" ? screen.width - off - width : Math.max(6, Math.min(screen.width - width - 6, cx - width / 2)))
        bottom: Math.round(dock.vert ? Math.max(6, Math.min(screen.height - height - 34, screen.height - dock.oy - cx - height / 2)) : off) }
    implicitWidth: 320; implicitHeight: 34 + Math.min(10, list.length) * rowH + 8
    exclusionMode: ExclusionMode.Ignore; color: "transparent"
    WlrLayershell.namespace: "rofi"; WlrLayershell.layer: WlrLayer.Overlay
    Loader { active: p.visible; sourceComponent: GlassShadow { screen: p.screen; bx: p.margins.left; by: p.screen.height - p.margins.bottom - p.height; bw: p.width; bh: p.height
        boxes: [{ x: 0, y: 0, w: bw, h: bh, r: 18 }] } }
    HoverHandler { id: hov }
    GlassSlab { anchors.fill: parent; cornerR: 18; look: p.look }
    Text { x: 16; y: 10; text: p.key ? p.dock.nameOf(p.key) : ""; color: p.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
    Text { anchors { right: parent.right; rightMargin: 16 } y: 12; color: p.look.dim; font.family: Theme.font; font.pixelSize: 11
        text: { const m = p.list.filter(t => t.minimized).length; return m ? m + " minimised" : p.list.length + " windows" } }
    ListView {
        x: 6; y: 34; width: parent.width - 12; height: parent.height - 40; clip: true; model: p.list; boundsBehavior: Flickable.StopAtBounds
        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view.width; height: p.rowH; radius: 12
            color: rm.containsMouse ? Theme.deep : "transparent"
            Behavior on color { ColorAnimation { duration: 90 } }
            readonly property color tc: rm.containsMouse ? "white" : p.look.ink
            Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.minimized ? "◆" : row.modelData.activated ? "✓" : ""; color: row.tc; font.pixelSize: 10 }
            Text { x: 28; width: parent.width - 58; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.title || "Untitled"; textFormat: Text.PlainText; elide: Text.ElideRight
                color: row.tc; opacity: row.modelData.minimized || rm.containsMouse ? 1 : 0.8; font.family: Theme.font; font.pixelSize: 13 }
            MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true
                onClicked: m => { if (m.x > width - 30) { row.modelData.close(); return } const t = row.modelData; p.open = false; t.activate() } }
            Text { visible: rm.containsMouse; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } text: "\u{F0156}"; color: "white"; font.family: Theme.sym; font.pixelSize: 14 }
        }
    }
}
