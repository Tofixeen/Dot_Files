import QtQuick
import Quickshell
import Quickshell.Wayland

// macOS drop-down menu. items: array of
//   {sep:true} | {header:"Text"} | {info:"Text"} (dim, not clickable)
//   {text, glyph, right, check, disabled, danger, action, keep}   normal row
//   {switchRow:"Wi-Fi", on, action}                               bold title + switch
//   {slider:value0..100, glyph, move:fn(v)}                       slider row
//   {volume:value0..max, max, title, icon, muted, move:fn(v), mute:fn}  one window's volume: icon, title, slider, mute button
//   {text, sub:[items]}                                           opens a submenu to the right (▸)
// Any row can have ctx: () => [items]: its own menu, opened at the pointer by a right click (keyboard: Menu key or Shift+F10).
PanelWindow {   // a layer surface, not an xdg popup: no pointer grab, so the bar keeps hover tracking
    id: m
    property var bar
    property var items: []
    property real wantX: 0              // where the menu would like to start; ax keeps it on the screen
    property int menuWidth: 240         // smallest width; the menu grows to fit its rows, up to maxWidth
    readonly property int maxWidth: 440
    readonly property int pad: 6        // same space on all four sides
    readonly property int panelWidth: Math.max(menuWidth, Math.min(maxWidth, fitW + 2 * pad))
    readonly property int headH: search ? 34 : 0
    readonly property int lead: items.some(d => "check" in d) ? 22 : 10   // room for ✓ only if a row can have one
    property real ax: Math.max(0, Math.min(screen.width - implicitWidth - 4, wantX))
    // Rows live in a ListModel that only grows or shrinks at the end: a status refresh updates the texts
    // in place instead of rebuilding every row (that lost the hover and broke slider drags).
    property real fitW: 0
    ListModel { id: rows }
    function sync() {
        while (rows.count > items.length) rows.remove(rows.count - 1);
        while (rows.count < items.length) rows.append({});
        fit();
    }
    function fit() {   // only grows while open, so live values do not make the menu wobble
        let w = fitW;
        for (let i = 0; i < rep.count; i++) { const it = rep.itemAt(i); if (it) w = Math.max(w, it.implicitWidth) }
        fitW = Math.ceil(w);
    }
    function reset() { hi = -1; subIdx = -1; hoverT.stop(); blinkT.stop(); blink = false; pending = null; fitW = 0; rows.clear(); sf.text = ""; flick.contentY = 0; openedAt = Date.now() }
    property bool search: false         // Help menu: a search field above the rows, like macOS
    property string query: ""
    signal dismissed()
    readonly property var look: Theme.look(ax, ay, implicitWidth, implicitHeight)
    property int hi: -1                 // highlighted row (mouse or arrow keys)
    property var anchorWin: bar
    property real ay: bar.height
    property var parentMenu: null       // set on submenus
    readonly property var rootMenu: parentMenu ? parentMenu.rootMenu : m
    function closeAll() { rootMenu.visible = false }
    function selectable(i) { const d = items[i]; return d && !d.sep && d.header === undefined && d.info === undefined && d.slider === undefined && d.volume === undefined && !d.disabled && (d.action || d.sub || d.switchRow !== undefined) }
    // ---- submenu ----
    property int subIdx: -1
    property real subY: 0
    function openSub(i, focusIt) {
        const r = rowAt(i); if (!r) return;
        subY = r.mapToItem(null, 0, 0).y - 2 - pad;
        subIdx = i;
        if (focusIt && subL.item) { subKeys = true; subL.item.pickFirst = true; subL.item.hi = -1; subL.item.step(1) }
    }
    // ---- the right click menu of a row ----
    // It keeps the rows it was opened with: a Wi-Fi scan may reorder the list below it meanwhile,
    // and "Forget" must still mean the network that was clicked.
    property bool ctxOn: false
    property var ctxItems: []
    property string ctxName: ""         // the row it belongs to stays highlighted, wherever it moves
    property point ctxAt: Qt.point(0, 0)
    property bool isCtx: false          // this menu is such a menu
    function nameOf(d) { return d ? String(d.text ?? d.title ?? d.switchRow ?? "") : "" }
    function owns(i) { return ctxOn && nameOf(items[i]) === ctxName && (i === subIdx || nameOf(items[subIdx]) !== ctxName) }
    function openCtx(i, x, y, withKeys) {
        const d = items[i]; closeSub();
        if (!d || fresh() || blinkT.running) return;
        if (!d.ctx) { if (d.sub && !d.disabled) openSub(i, false); return }
        const list = d.ctx(); if (!list || !list.length) return;
        hoverT.stop(); hi = -1; ctxItems = list; ctxName = nameOf(d); ctxAt = Qt.point(ax + x, ay + y); ctxOn = true; subIdx = i;
        if (withKeys && subL.item) { subKeys = true; subL.item.step(1) }
    }
    property bool subKeys: false        // the keyboard is inside the submenu: this menu passes its keys on
    property bool pickFirst: false      // opened with the keyboard: start on the first row
    onSubIdxChanged: if (subIdx < 0) { subKeys = false; ctxOn = false; ctxItems = []; ctxName = "" }
    function closeSub() { subIdx = -1 }
    function rowAt(i) { for (const c of col.children) if (c.idx === i) return c; return null }
    function focusKeys() { keys.forceActiveFocus() }
    // open on a short rest; close late, so the pointer can cross other rows on its way into the submenu
    onHiChanged: { if (ctxOn) hoverT.stop(); else if (hi >= 0 && hi !== subIdx && (subIdx >= 0 || items[hi]?.sub)) hoverT.restart(); else hoverT.stop(); reveal() }
    Timer { id: hoverT; interval: m.subIdx >= 0 ? 240 : 140
        onTriggered: { if (m.ctxOn || m.hi < 0 || m.hi === m.subIdx) return; m.closeSub(); if (m.items[m.hi]?.sub && !m.items[m.hi].disabled) m.openSub(m.hi, false) } }
    function reveal() {   // keep the highlighted row in view when the menu scrolls
        const r = hi >= 0 ? rowAt(hi) : null; if (!r || !flick.interactive) return;
        if (r.y < flick.contentY) flick.contentY = r.y;
        else if (r.y + r.height > flick.contentY + flick.height) flick.contentY = r.y + r.height - flick.height;
    }
    Loader {
        id: subL
        active: m.visible && m.subIdx >= 0 && (m.ctxOn || !!m.items[m.subIdx]?.sub)
        source: "MacMenu.qml"
        onLoaded: {
            item.bar = m.bar; item.parentMenu = m; item.isCtx = m.ctxOn; item.anchorWin = m;
            item.screen = m.screen; item.menuWidth = 200;
            item.ax = Qt.binding(() => { if (!item) return 0; const r = m.ctxAt.x + 2, l = m.ctxAt.x - item.implicitWidth - 2;
                if (item.isCtx) return r + item.implicitWidth <= m.screen.width ? r : Math.max(0, l);
                const x = m.ax + m.implicitWidth - 8;   // right side, or left when there is no room
                return x + item.implicitWidth <= m.screen.width ? x : Math.max(0, m.ax - item.implicitWidth + 8) });
            item.ay = Qt.binding(() => !item ? 0 : Math.max(m.bar.height, Math.min(item.isCtx ? m.ctxAt.y - 4 : m.ay + m.subY, m.screen.height - item.implicitHeight - 4)));
            item.items = Qt.binding(() => m.ctxOn ? m.ctxItems : m.subIdx >= 0 && m.items[m.subIdx] ? (m.items[m.subIdx].sub || []) : []);
            item.visible = true;
        }
    }
    Connections { target: subL.item; ignoreUnknownSignals: true
        function onDismissed() { if (m.subIdx >= 0) { m.subIdx = -1; m.focusKeys() } } }
    // ---- macOS selection blink, then close and act ----
    property bool blink: false
    property var pending: null
    property int blinks: 0
    Timer { id: blinkT; interval: 55; repeat: true
        onTriggered: { m.blink = !m.blink; if (++m.blinks >= 4) { stop(); m.blink = false; const d = m.pending; m.pending = null; m.closeAll(); if (d) d.action() } } }
    // ---- type to select ----
    function seek(ch) {
        for (let k = 1; k <= items.length; k++) {
            const i = (Math.max(hi, -1) + k) % items.length;
            if (selectable(i) && ((items[i].text || items[i].switchRow || "").toLowerCase().startsWith(ch))) { hi = i; return true }
        }
        return false;
    }
    function step(dir) {
        for (let k = 1; k <= items.length; k++) {
            const i = ((hi < 0 && dir < 0 ? items.length : hi) + dir * k + items.length * 2) % items.length;
            if (selectable(i)) { hi = i; return }
        }
    }
    onItemsChanged: { sync(); if (hi >= items.length) hi = -1 }
    anchors { top: true; left: true }
    margins { left: Math.round(ax); top: Math.round(ay) }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "rofi"            // dwl glasslayers: blurred wallpaper behind = macOS vibrancy
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false
    implicitWidth: panelWidth + 8
    implicitHeight: Math.min(col.implicitHeight + 2 * pad + headH + 6, screen.height - bar.height - 8)
    color: "transparent"
    property real openedAt: 0
    function fresh() { return Date.now() - openedAt < 350 }      // a click right after opening is the opening click's tail
    // rows and size are ready before the window exists: it used to appear as a thin line and then jump to its size
    property bool ready: false
    function prepare() { reset(); sync(); col.forceLayout(); fit(); col.forceLayout(); ready = true }
    function open() { prepare(); visible = true }
    onVisibleChanged: { if (visible) { if (!ready) prepare(); ready = false } else reset(); if (visible) { if (pickFirst) step(1); grabKeys() } else dismissed() }
    function grabKeys() { (search ? sf : keys).forceActiveFocus() }
    onSearchChanged: { if (!search) query = ""; if (visible) grabKeys() }
    Item {
        id: keys; focus: true
        Keys.onPressed: e => m.handleKey(e)
    }
    function handleKey(e) {
            if ((subKeys || ctxOn) && subL.item) { subL.item.handleKey(e); return }
            if (e.key === Qt.Key_Down) m.step(1);
            else if (e.key === Qt.Key_Up) m.step(-1);
            else if (e.key === Qt.Key_Home) { m.hi = -1; m.step(1) }
            else if (e.key === Qt.Key_End) { m.hi = -1; m.step(-1) }
            else if (e.key === Qt.Key_Menu || e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier)) { const r = m.hi >= 0 ? m.rowAt(m.hi) : null; if (r) { const p = r.mapToItem(null, 40, r.height); m.openedAt = 0; m.openCtx(m.hi, p.x, p.y, true) } }
            else if (e.key === Qt.Key_Left) { if (m.parentMenu) m.visible = false; else m.bar.stepMenu(-1) }
            else if (e.key === Qt.Key_Right) { if (m.hi >= 0 && m.items[m.hi].sub) m.openSub(m.hi, true); else m.rootMenu.bar.stepMenu(1) }
            else if (e.key === Qt.Key_Escape) { if (m.isCtx) m.visible = false; else m.closeAll() }
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) && m.hi >= 0) {
                const d = m.items[m.hi]; if (d.sub) m.openSub(m.hi, true); else if (d.switchRow !== undefined) d.action(); else m.fire(d, m.hi);
            } else if (e.text && /^[\w]$/.test(e.text)) m.seek(e.text.toLowerCase());
            else return;
            e.accepted = true;
    }

    Loader {   // drop shadow
        active: m.visible
        sourceComponent: GlassShadow {
            screen: m.screen
            bx: Math.round(m.ax) + 4; by: Math.round(m.ay) + 2; bw: m.implicitWidth - 8; bh: m.implicitHeight - 6
            boxes: [{ x: 0, y: 0, w: bw, h: bh, r: 14 }]
        }
    }
    Rectangle {
        id: bg; anchors { fill: parent; margins: 4; topMargin: 2 } radius: 14
        color: "transparent"
        GlassSlab { anchors.fill: parent; cornerR: 14; look: m.look }
        Rectangle {   // macOS Help search field
            id: sfBox; visible: m.search; x: m.pad + 2; y: m.pad + 2; width: parent.width - 2 * x; height: 26; radius: 7
            color: m.look.field; border.width: sf.activeFocus ? 2 : 1
            border.color: sf.activeFocus ? Theme.accent : m.look.line
            Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: "\u{F0349}"; font.family: Theme.sym; font.pixelSize: 13; color: m.look.dim }
            Text { x: 28; anchors.verticalCenter: parent.verticalCenter; visible: !sf.text; text: "Search menus"; color: m.look.dim; font.family: Theme.font; font.pixelSize: 13 }
            TextInput {
                id: sf; x: 28; width: parent.width - 36; anchors.verticalCenter: parent.verticalCenter
                color: m.look.ink; font.family: Theme.font; font.pixelSize: 13; selectByMouse: true; clip: true
                onTextChanged: { m.query = text; m.hi = -1 }
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Down) m.step(1);
                    else if (e.key === Qt.Key_Up) m.step(-1);
                    else if (e.key === Qt.Key_Escape) m.closeAll();
                    else if (e.key === Qt.Key_Left && !sf.text) m.bar.stepMenu(-1);
                    else if (e.key === Qt.Key_Right && !sf.text) m.bar.stepMenu(1);
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        if (m.hi < 0) m.step(1);
                        if (m.hi >= 0) { const d = m.items[m.hi]; m.openedAt = 0; m.fire(d, m.hi) }
                    } else return;
                    e.accepted = true;
                }
            }
        }
        Flickable {   // scrolls only when a menu is taller than the screen
            id: flick; x: m.pad; y: m.pad + m.headH; width: parent.width - 2 * m.pad; height: parent.height - y - m.pad
            contentHeight: col.implicitHeight; interactive: contentHeight > height + 1; clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col; width: m.panelWidth - 2 * m.pad   // not the window: it has no width before it is shown
                Repeater {
                    id: rep; model: rows
                    delegate: Loader {
                        required property int index
                        property int idx: index
                        property var d: m.items[index] ?? ({})
                        width: col.width
                        sourceComponent: d.sep ? sepC : d.header !== undefined ? headC : d.info !== undefined ? infoC
                            : d.switchRow !== undefined ? swC : d.slider !== undefined ? slC : d.volume !== undefined ? volC : rowC
                        onImplicitWidthChanged: m.fit()
                        MouseArea { z: 1; anchors.fill: parent; acceptedButtons: Qt.RightButton   // left clicks and hovering go to the row below
                            onClicked: e => { const p = mapToItem(null, e.x, e.y); m.openCtx(index, p.x, p.y, false) } }
                        MouseArea { z: 2; anchors.fill: parent; enabled: m.ctxOn; onClicked: m.closeSub() }   // a click beside the right click menu only closes that
                    }
                }
            }
        }
    }

    function fire(d, i) {
        if (ctxOn) { closeSub(); return }
        if (d.disabled || !d.action || blinkT.running || fresh()) return;
        if (d.keep) { d.action(); return }
        pending = d; if (i !== undefined) hi = i; blinks = 0; blinkT.start();
    }

    Component { id: sepC; Item { implicitHeight: 11; Rectangle { anchors.centerIn: parent; width: parent.width - 20; height: 1; color: m.look.line } } }
    Component { id: headC; Text {
        text: d.header; leftPadding: 10; topPadding: 4; bottomPadding: 3
        color: m.look.dim; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold } }
    Component { id: infoC; Item {   // long lines wrap; only fixed-width tables may widen the menu
        implicitWidth: d.mono ? it.implicitWidth + 20 : 0; implicitHeight: it.implicitHeight + 4
        Text { id: it; x: 10; y: 2; width: parent.width - 20; text: d.info ?? ""
            wrapMode: d.mono ? Text.NoWrap : Text.Wrap; textFormat: Text.StyledText
            color: m.look.dim; font.family: d.mono ? "JetBrainsMono Nerd Font" : Theme.font; font.pixelSize: 12 } } }
    Component { id: rowC; Rectangle {
        implicitHeight: 24; radius: 8   // concentric with the panel: 14 - pad
        readonly property int tx: m.lead + (d.glyph ? 22 : 0)
        implicitWidth: tx + lb.implicitWidth + (rt.text ? 24 + rt.implicitWidth : 0) + 10
        readonly property bool lit: (m.ctxOn ? m.owns(idx) : (!!d.action || !!d.sub) && (m.hi === idx || m.subIdx === idx)) && !d.disabled && !(m.blink && m.pending && m.hi === idx)
        color: lit ? (d.danger ? Theme.red : Theme.deep) : "transparent"
        gradient: lit ? hiGrad : null
        Gradient { id: hiGrad
            GradientStop { position: 0; color: d.danger ? Qt.lighter(Theme.red, 1.15) : Theme.deep }
            GradientStop { position: 1; color: d.danger ? Theme.red : Theme.deep } }
        readonly property color tc: d.disabled ? m.look.faint : lit ? "white" : (d.danger ? (m.look.bright ? Theme.inkRed : "#ff6961") : m.look.ink)
        Text { x: 7; anchors.verticalCenter: parent.verticalCenter; text: d.check ? "✓" : ""; color: parent.tc; font.pixelSize: 12; font.weight: Font.Bold }
        Text {
            id: gl; x: m.lead; anchors.verticalCenter: parent.verticalCenter; visible: !!d.glyph
            text: d.glyph ?? ""; color: parent.tc; font.family: Theme.sym; font.pixelSize: 14 }
        Text {
            id: lb; anchors { left: parent.left; leftMargin: parent.tx; right: rt.left; rightMargin: rt.text ? 12 : 0; verticalCenter: parent.verticalCenter }
            text: d.text ?? ""; elide: Text.ElideRight; color: parent.tc
            font.family: Theme.font; font.pixelSize: 13; font.weight: d.bold ? Font.DemiBold : Font.Normal }
        Text {
            id: rt; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: d.sub ? "\u{F0142}" : d.right ?? ""; color: d.disabled ? parent.tc : parent.lit ? "white" : m.look.dim
            font.family: d.sub || /[\u{F0000}-\u{FFFFF}]/u.test(d.right ?? "") ? Theme.sym : Theme.font; font.pixelSize: 12 }
        MouseArea { anchors.fill: parent; hoverEnabled: true
            onClicked: { if (m.fresh()) return; if (d.disabled) return; if (d.sub) m.openSub(idx, false); else m.fire(d, idx) }
            onEntered: m.hi = idx; onExited: if (m.hi === idx && m.subIdx !== idx) m.hi = -1 }
    } }
    Component { id: swC; Rectangle {
        implicitHeight: d.plain ? 28 : 30; radius: 8
        implicitWidth: sl.x + sl.implicitWidth + 24 + (d.title ? sr.implicitWidth : 38) + 10
        color: m.hi === idx && !d.title ? m.look.hover : "transparent"   // shows where the arrow keys are
        Text { id: sl; x: d.plain ? m.lead : 10; anchors.verticalCenter: parent.verticalCenter; text: d.switchRow ?? ""; color: m.look.ink
            font.family: Theme.font; font.pixelSize: 13; font.weight: d.plain ? Font.Normal : Font.Bold }
        Text { id: sr; visible: !!d.title && !!d.right; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: d.right ?? ""; color: m.look.dim; font.family: Theme.font; font.pixelSize: 13 }
        LiquidSwitch {   // MacShell's Tahoe switch
            visible: !d.title
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            checked: !!d.on; accent: Theme.accent; dark: !m.look.bright
            onToggled: if (d.action && !m.fresh()) d.action()
        }
    } }
    Component { id: volC; Item {
        implicitHeight: 46
        Rectangle { anchors.fill: parent; radius: 8; color: m.look.hover; visible: m.owns(idx) }
        Image { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 26; height: 26; sourceSize: Qt.size(52, 52); source: d.icon ?? "" }
        Text { x: 10; width: 26; anchors.verticalCenter: parent.verticalCenter; visible: !d.icon; horizontalAlignment: Text.AlignHCenter; text: "\u{F0387}"; color: m.look.dim; font.family: Theme.sym; font.pixelSize: 20 }
        Text { x: 46; y: 4; width: pc.x - x - 8; text: d.title ?? ""; textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1
            horizontalAlignment: Text.AlignLeft   // Arabic titles too: next to the icon
            color: m.look.ink; font.family: Theme.font; font.pixelSize: 13 }
        Text { id: pc; anchors { right: parent.right; rightMargin: 10 } y: 5; text: d.muted ? "Muted" : (d.volume ?? 0) + "%"
            color: m.look.dim; font.family: Theme.font; font.pixelSize: 12 }
        MacSlider { x: 38; y: 20; width: parent.width - x - 36; height: 24; ink: m.look.ink; max: d.max ?? 100
            value: d.muted ? 0 : d.volume ?? 0; onMoved: v => d.move(v) }
        Rectangle { anchors { right: parent.right; rightMargin: 6 } y: 21; width: 24; height: 22; radius: 7
            color: mu.containsMouse ? m.look.hover : "transparent"
            Text { anchors.centerIn: parent; text: d.muted ? "\u{F075F}" : "\u{F057E}"; color: d.muted ? m.look.dim : m.look.ink; font.family: Theme.sym; font.pixelSize: 14 }
            MouseArea { id: mu; anchors.fill: parent; hoverEnabled: true; onClicked: if (!m.fresh()) d.mute() } }
    } }
    Component { id: slC; Item {
        implicitHeight: 32
        MacSlider { anchors { fill: parent; leftMargin: 4; rightMargin: 4 } ink: m.look.ink; value: d.slider ?? 0; glyph: d.glyph ?? ""; onMoved: v => d.move(v) }
    } }
}
