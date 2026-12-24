import QtQuick
import Quickshell

// One notification, macOS style: app icon, title, time, text, optional picture and buttons.
// Used by the banners (Notifications.qml) and the Notification Center (Widgets.qml).
Item {
    id: c
    property var n: null                // the Notification
    property var look: Theme.panel
    property int count: 1               // more than one: a stack of the same app
    property int bodyLines: 3
    property bool compact: false        // fixed height, no buttons
    readonly property bool hovered: hov.hovered
    readonly property var buttons: compact ? [] : (n?.actions ?? []).filter(a => a.identifier !== "default" && a.text)
    signal opened()
    signal closed()
    implicitHeight: Math.max(64, col.implicitHeight + 24)

    function when(t) { const m = Math.floor((Theme.now - t) / 60000); return m < 1 ? "now" : m < 60 ? m + "m ago" : m < 1440 ? Math.floor(m / 60) + "h ago" : Math.floor(m / 1440) + "d ago" }
    function iconFor(n) {
        if (!n) return "";
        const e = n.desktopEntry ? DesktopEntries.byId(n.desktopEntry) : DesktopEntries.heuristicLookup(n.appName);
        for (const i of [n.appIcon, e?.icon, n.appName.toLowerCase()]) {
            if (!i) continue;
            if (/^(\/|file:|image:)/.test(i)) return i.startsWith("/") ? "file://" + i : i;
            const p = Quickshell.iconPath(i, true); if (p) return p;
        }
        return Quickshell.iconPath("preferences-system-notifications", "dialog-information");
    }

    HoverHandler { id: hov }
    MouseArea { anchors.fill: parent; onClicked: c.opened() }
    Item {   // the edge of the next card of a stack, only what sticks out below
        visible: c.count > 1; x: 14; y: parent.height; width: parent.width - 28; height: 7; clip: true
        GlassSlab { y: 7 - height; width: parent.width; height: 50; cornerR: 18; look: c.look; opacity: 0.75 }
    }
    GlassSlab { anchors.fill: parent; cornerR: 22; look: c.look }
    Image {
        id: ic; x: 13; y: 13; width: 38; height: 38; sourceSize: Qt.size(76, 76); asynchronous: true
        source: c.iconFor(c.n); fillMode: Image.PreserveAspectFit
    }
    Column {
        id: col; x: 62; y: 12; width: parent.width - x - 14 - (pic.visible ? 48 : 0); spacing: 2
        Item { width: parent.width; height: t.height
            Text { id: t; width: parent.width - w.width - 8; text: c.n?.summary || c.n?.appName || ""; textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1
                color: c.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold }
            Text { id: w; anchors.right: parent.right; anchors.baseline: t.baseline; text: c.count > 1 ? c.count + " · " + c.when(Theme.times[c.n?.id] ?? Theme.now) : c.when(Theme.times[c.n?.id] ?? Theme.now)
                color: c.look.dim; font.family: Theme.font; font.pixelSize: 11 }
        }
        Text { width: parent.width; visible: text !== ""; text: (c.n?.body ?? "").trim(); textFormat: Text.StyledText; wrapMode: Text.Wrap; maximumLineCount: c.bodyLines; elide: Text.ElideRight
            color: c.look.ink; opacity: 0.9; linkColor: c.look.ink; font.family: Theme.font; font.pixelSize: 13; onLinkActivated: l => Qt.openUrlExternally(l) }
        Row { visible: c.buttons.length > 0; spacing: 8; topPadding: 6
            Repeater { model: c.buttons.slice(0, 3)
                delegate: Rectangle { required property var modelData
                    width: Math.min(140, bt.implicitWidth + 24); height: 24; radius: 12
                    color: bm.containsMouse ? c.look.press : c.look.track
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text { id: bt; anchors.centerIn: parent; width: Math.min(implicitWidth, 120); elide: Text.ElideRight; text: modelData.text; color: c.look.ink; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium }
                    MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; onClicked: { modelData.invoke(); if (c.n && !c.n.resident) c.closed() } } } } }
    }
    Image { id: pic; visible: source != ""; source: c.n?.image && !c.n.image.startsWith("image://icon/") && c.n.image !== c.n.appIcon ? c.n.image : ""; anchors { right: parent.right; rightMargin: 13; top: parent.top; topMargin: 30 }
        width: 38; height: 38; sourceSize: Qt.size(76, 76); fillMode: Image.PreserveAspectCrop; asynchronous: true }
    Rectangle {   // ✕ in the corner while the pointer is there
        x: 5; y: 5; width: 20; height: 20; radius: 10; color: c.look.bright ? "#f2f2f4" : "#5a5a5e"
        opacity: hov.hovered ? 1 : 0; visible: opacity > 0; scale: xm.pressed ? 0.88 : 1
        Behavior on opacity { NumberAnimation { duration: 130 } }
        border.color: Qt.rgba(0, 0, 0, 0.2)
        Text { anchors.centerIn: parent; text: "\u{F0156}"; color: c.look.ink; font.family: Theme.sym; font.pixelSize: 13 }
        MouseArea { id: xm; anchors.fill: parent; onClicked: c.closed() }
    }
}
