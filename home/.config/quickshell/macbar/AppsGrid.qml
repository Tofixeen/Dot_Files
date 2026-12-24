import QtQuick
import Quickshell
import Quickshell.Wayland

// "Apps" of macOS Tahoe: a glass panel with a search field, categories and the grid of apps.
// For people who like the keyboard: type to search, arrows, Return opens, Ctrl+Return opens in a terminal to see
// the messages. The line at the bottom shows the command. Right click: Add to Dock and more.
Scope {
    id: g
    property var sp                     // Spotlight.qml: app list, scores, how often each app is used
    readonly property var s: sp.s
    readonly property var dock: s.dock_
    readonly property bool open: s.appsOpen && sp.screen === Quickshell.screens[0]
    property string cat: ""
    property int hi: 0
    readonly property string q: input.text.trim().toLowerCase()
    readonly property int cols: 7
    readonly property int cw: 116
    readonly property int ch: 112
    readonly property var cats: [["", "All"], ["Utility System Settings", "Utilities"], ["Network", "Internet"], ["Development", "Developer"], ["AudioVideo Audio Video", "Media"], ["Graphics", "Graphics"], ["Office Education Science", "Productivity"], ["Game", "Games"]]
    readonly property var list: {
        if (!open) return [];
        const c = cat ? cat.split(" ") : null, a = [];
        for (const e of sp.appList) {
            if (c && !q && !e.categories.some(x => c.includes(x))) continue;
            const v = q ? sp.score(e, q) : 1; if (v) a.push({ e: e, v: q ? v + 4 * Math.log2(1 + (sp.use[e.id] || 0)) : 0 });
        }
        return a.sort((x, y) => y.v - x.v || x.e.name.localeCompare(y.e.name)).map(x => x.e);
    }
    readonly property var often: open && !q && !cat ? sp.appList.filter(e => sp.use[e.id]).sort((a, b) => sp.use[b.id] - sp.use[a.id]).slice(0, cols) : []
    readonly property var cur: list[hi] ?? null
    onQChanged: hi = 0
    onCatChanged: { hi = 0; grid.contentY = grid.originY }
    onOpenChanged: { menu.visible = false; if (open) { input.text = ""; cat = ""; hi = 0; Theme.panel = Theme.look((sp.screen.width - win.width) / 2, win.margins.top, win.width, win.height); input.forceActiveFocus(); Qt.callLater(() => grid.positionViewAtBeginning()) } }
    function close() { s.appsOpen = false }
    property bool keys: true            // the menu has the keyboard while it is open; dwl gives it back only after the menu is gone
    Timer { id: keysBack; interval: 80; onTriggered: { g.keys = true; input.forceActiveFocus() } }
    function run(e) { if (!e) return; close(); sp.start(e) }
    function runTerm(e) { if (!e) return; close(); Quickshell.execDetached(["setsid", "-f", "st", "-e", "sh", "-c", '"$@"; echo; echo "[ended with code $?]"; read -r _', "sh"].concat(e.command)) }
    function winsOf(e) { return e ? dock.wins[dock.keyOf(e.id)] ?? [] : [] }
    function items(e) {
        if (!e) return [];
        const k = dock.keyOf(e.id), kept = dock.pins.includes(k), w = winsOf(e), a = [{ text: "Open", bold: true, action: () => run(e) }];
        for (const x of e.actions) a.push({ text: x.name, action: () => { close(); x.execute() } });
        a.push({ sep: true }, { text: kept ? "Remove from Dock" : "Add to Dock", glyph: kept ? "\u{F0374}" : "\u{F0415}", action: () => dock.keep(k, !kept) }, { sep: true },
               { text: "Open in Terminal", action: () => runTerm(e) },
               { text: "Copy Command", action: () => sp.copy(e.command.join(" ")) });
        if (w.length) a.push({ sep: true }, { text: "Quit", action: () => { for (const t of w) t.close() } });
        return a;
    }
    function step(d) { if (list.length) { hi = Math.max(0, Math.min(list.length - 1, hi + d)); grid.positionViewAtIndex(hi, GridView.Contain) } }

    PanelWindow {   // a click anywhere else closes it
        screen: g.sp.screen; visible: g.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: g.close() }
    }
    GlassShadow { screen: g.sp.screen; open: g.open; strength: 0.4; bx: (g.sp.screen.width - win.width) / 2; by: win.margins.top; bw: win.width; bh: win.height; boxes: [{ x: 0, y: 0, w: bw, h: bh, r: 32 }] }
    component Tile: Item {
        id: tile
        property var e
        property bool lit: false
        signal hover()
        width: g.cw; height: g.ch
        Rectangle { anchors { fill: parent; margins: 3 } radius: 20; color: Theme.panel.hover; opacity: tile.lit || tm.containsMouse ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
        Image { id: im; anchors.horizontalCenter: parent.horizontalCenter; y: 12; width: 60; height: 60; sourceSize: Qt.size(120, 120); asynchronous: true; smooth: true
            source: tile.e ? Quickshell.iconPath(tile.e.icon, "application-x-executable") : ""; scale: tm.pressed ? 0.9 : 1; Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } } }
        Text { x: 6; width: parent.width - 12; y: 79; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: tile.e?.name ?? ""; textFormat: Text.PlainText; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium }
        Rectangle { visible: g.winsOf(tile.e).length > 0; anchors.horizontalCenter: parent.horizontalCenter; y: 98; width: 4; height: 4; radius: 2; color: Theme.panel.ink }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPositionChanged: tile.hover()
            onClicked: m => {
                if (menu.visible) { menu.visible = false; if (m.button === Qt.LeftButton) return }
                if (m.button === Qt.LeftButton) { g.run(tile.e); return }
                const pt = tile.mapToItem(null, m.x, m.y);
                menu.app = tile.e; menu.wantX = win.left0 + pt.x; menu.wantY = win.margins.top + pt.y; menu.visible = true } }
    }
    PanelWindow {
        id: win
        screen: g.sp.screen; visible: g.open
        readonly property real left0: (g.sp.screen.width - width) / 2
        anchors.top: true
        margins.top: Math.round((g.sp.screen.height - height) * 0.42)
        exclusionMode: ExclusionMode.Ignore; color: "transparent"
        implicitWidth: g.cols * g.cw + 40; implicitHeight: Math.min(g.sp.screen.height - 190, 680)
        WlrLayershell.namespace: "rofi"; WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible && g.keys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        GlassSlab { anchors.fill: parent; cornerR: 32; look: Theme.panel }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: menu.visible = false }
        Text { x: 26; y: 17; height: 32; verticalAlignment: Text.AlignVCenter; text: "\u{F0349}"; color: Theme.panel.dim; font.family: Theme.sym; font.pixelSize: 22 }
        TextInput {
            id: input; x: 58; y: 17; width: parent.width - 90; height: 32; verticalAlignment: TextInput.AlignVCenter; focus: true; clip: true; selectByMouse: true
            color: Theme.panel.ink; selectionColor: Theme.accent; font.family: Theme.font; font.pixelSize: 20
            Text { height: 32; verticalAlignment: Text.AlignVCenter; visible: !input.text; text: "Search Apps"; color: Theme.panel.dim; font: input.font }
            Keys.onPressed: e => {
                const c = e.modifiers & Qt.ControlModifier;
                if (e.key === Qt.Key_Escape) { if (input.text) input.text = ""; else g.close() }
                else if (e.key === Qt.Key_Down || c && e.key === Qt.Key_J) g.step(g.cols);
                else if (e.key === Qt.Key_Up || c && e.key === Qt.Key_K) g.step(-g.cols);
                else if (e.key === Qt.Key_Right || c && e.key === Qt.Key_L) g.step(1);
                else if (e.key === Qt.Key_Left || c && e.key === Qt.Key_H) g.step(-1);
                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { const i = g.cats.findIndex(x => x[0] === g.cat), n = g.cats.length; g.cat = g.cats[(i + (e.key === Qt.Key_Tab ? 1 : n - 1)) % n][0] }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (c) g.runTerm(g.cur); else g.run(g.cur) }
                else return;
                e.accepted = true }
        }
        Row {
            x: 22; y: 60; spacing: 8
            Repeater { model: g.cats
                delegate: Rectangle { required property var modelData
                    readonly property bool on: g.cat === modelData[0]
                    width: ct.implicitWidth + 26; height: 28; radius: 14; color: on ? Theme.deep : cm.containsMouse ? Theme.panel.press : Theme.panel.track
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Text { id: ct; anchors.centerIn: parent; text: modelData[1]; color: parent.on ? "white" : Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                    MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; onClicked: g.cat = modelData[0] } } }
        }
        GridView {
            id: grid; x: 20; y: 98; width: g.cols * g.cw; height: parent.height - y - 38; clip: true
            cellWidth: g.cw; cellHeight: g.ch; model: g.list; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 400
            header: Item { width: grid.width; height: g.often.length ? g.ch + 46 : 0; visible: height > 0
                Text { x: 8; y: 4; text: "Suggestions"; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold }
                Row { y: 20; Repeater { model: g.often; delegate: Tile { required property var modelData; e: modelData } } }
                Rectangle { x: 8; y: g.ch + 30; width: parent.width - 16; height: 1; color: Theme.panel.line } }
            delegate: Tile { required property var modelData; required property int index; e: modelData; lit: index === g.hi; onHover: g.hi = index }
        }
        Text { visible: !g.list.length; anchors.centerIn: grid; text: "No Results"; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 16 }
        Text { anchors { left: parent.left; leftMargin: 28; right: hint.left; rightMargin: 16; bottom: parent.bottom; bottomMargin: 13 } elide: Text.ElideMiddle; textFormat: Text.PlainText
            text: { const n = g.winsOf(g.cur).length; return g.cur ? "$ " + g.cur.command.join(" ") + (n ? "   ·   " + n + (n > 1 ? " windows open" : " window open") : "") : "" }
            color: Theme.panel.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
        Text { id: hint; anchors { right: parent.right; rightMargin: 28; bottom: parent.bottom; bottomMargin: 13 } text: "⏎ open    ⌃⏎ in terminal    ⇥ category"; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11 }
    }
    MacMenu {
        id: menu
        property var app: null
        property real wantY: 0
        screen: g.sp.screen; menuWidth: 200
        bar: QtObject { readonly property real height: 28; function stepMenu(dir) {} }
        items: app ? g.items(app) : []
        ay: Math.max(28, Math.min(wantY, screen.height - implicitHeight - 6))
        onVisibleChanged: if (visible) { keysBack.stop(); g.keys = false } else keysBack.restart()
    }
}
