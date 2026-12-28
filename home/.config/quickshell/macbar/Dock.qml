import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Qt.labs.folderlistmodel

// macOS Dock for dwl. Left of the line: Finder, the kept apps, then running apps that are not kept.
// Right of it: the Downloads stack (DockFan.qml) and the Trash.
// Windows come from dwl (src/dwl/dock.h) through ToplevelManager; dwl is told where each icon is, so a
// minimised window pours into the icon of its app. Saved in ~/.local/state/macbar/dock.json.
//
// Flow: wins (windows by app) + pins -> sync() -> tiles (ListModel) -> geo (places, magnification) -> delegates.
PanelWindow {
    id: dock
    property var shell
    // When the display goes off (idle) its surface is gone for good: open a new one when a display is back.
    // Only a real display has a size and a name; Qt puts a nameless placeholder in between.
    // With several displays: a Dock that hides is one Dock that comes to the active display (not while it is in use).
    // With hiding off every display has its own and they stay: this one, and one with `fixed` for each other display (shell.qml).
    property var fixed: null
    readonly property var wanted: fixed ? fixed : !hiding && display && Quickshell.screens.includes(display) ? display : s.screenNow && s.screenNow.name !== "" && s.screenNow.width > 0 ? s.screenNow : null
    property var display: null
    function follow() { if (!display || !Quickshell.screens.includes(display) || !(menu.visible || fan.open || ma.pressed || drop.containsDrag)) display = wanted }
    onWantedChanged: follow()
    Component.onCompleted: { if (fixed) apply(s.dock_); follow() }   // the file may still hold the choice before
    // a display right behind this edge: the pointer does not stop there, so the place that calls the Dock is wider
    readonly property bool passage: !!screen && Quickshell.screens.some(d => d !== screen && (vert
        ? Math.abs(pos === "left" ? d.x + d.width - screen.x : d.x - screen.x - screen.width) < 2 && d.y < screen.y + screen.height && d.y + d.height > screen.y
        : Math.abs(d.y - screen.y - screen.height) < 2 && d.x < screen.x + screen.width && d.x + d.width > screen.x))
    visible: false
    readonly property bool on: s.dockOn             // Desktop Switches
    onOnChanged: { closeAll(); visible = false; if (on) backT.restart() }
    onDisplayChanged: { visible = false; if (display) backT.restart() }
    Timer { id: backT; interval: 150; running: true; onTriggered: if (dock.display && dock.on) { dock.screen = dock.display; dock.visible = true; hideT.restart(); places.restart() } }
    readonly property var s: shell

    // ---------- settings ----------
    readonly property string finder: "org.gnome.Nautilus"
    property var pins: ["launchpad", "floorp", "st", "code-oss", "obsidian", "cz.viceverse.serein", "spotify-launcher", "settings"]
    property int size: 46                           // as chosen; `icon` is what fits
    property string pos: "bottom"                   // or "left", "right"
    property int sideSize: 0                        // for the left and right: 0 = the same as `size`, -1 = as large as fits without scrolling
    property bool magnify: true
    property bool hiding: true
    readonly property real zoom: magnify ? Math.max(1.6, Math.min(2, size / icon)) : 1   // squeezed icons still grow to the chosen size
    FileView {
        id: store; path: dock.s.stateDir + "dock.json"; printErrors: false; blockLoading: true
        onLoaded: {
            let o; try { o = JSON.parse(text()) } catch (e) { return }
            if (!dock.fixed) dock.apply(o);
        }
    }
    function apply(o) {
        if (Array.isArray(o.pins)) pins = o.pins;
        if (o.size >= 28 && o.size <= 72) size = o.size;
        sideSize = o.sideSize === -1 || o.sideSize >= 16 && o.sideSize <= 72 ? o.sideSize : 0;
        const p = ["left", "right"].includes(o.pos) ? o.pos : "bottom";
        if (p !== pos) { closeAll(); visible = false; pos = p; if (display) backT.restart() }   // a new surface at the other edge
        magnify = o.magnify !== false; hiding = o.hiding !== false;   // hiding last: it makes the Docks of the other displays, which copy this one
        zone = pillH + gap; places.restart();
    }
    function save() {   // the first Dock writes the file (each FileView skips what it wrote last itself), the others change along
        const o = { pins: pins, size: size, magnify: magnify, hiding: hiding, pos: pos, sideSize: sideSize };
        if (fixed) { s.dock_.apply(o); s.dock_.save(); return }
        store.setText(JSON.stringify(o));
        for (const d of s.docks) if (d && d !== dock) d.apply(o);
    }
    function setHiding(v) { hiding = v; save() }
    function setPos(v) { apply({ pins: pins, size: size, magnify: magnify, hiding: hiding, pos: v, sideSize: sideSize }); save() }
    function posItems() { return [["left", "Left"], ["bottom", "Bottom"], ["right", "Right"]].map(p => ({ text: p[1], check: pos === p[0], action: () => Qt.callLater(s.dock_.setPos, p[0]) })) }
    function resize(v) { if (vert) sideSize = Math.max(16, Math.min(sideTop, Math.round(v))); else size = Math.max(28, Math.min(72, Math.round(v))); settle.restart() }

    // ---------- surface ----------
    // "Along" the Dock is x at the bottom and y at the sides; `depth` is the distance from the screen edge.
    readonly property bool vert: pos !== "bottom"
    readonly property real len: vert ? height : width
    readonly property real ox: pos === "right" && screen ? screen.width - width : 0    // this window on the screen
    readonly property real oy: screen ? screen.height - height : 0
    function along(e) { return vert ? e.y : e.x }
    function depth(e) { return pos === "left" ? e.x : pos === "right" ? width - e.x : height - e.y }
    // Icons shrink when the Dock would be longer than the screen, as in macOS. At the sides too: no size
    // hides an icon; it only scrolls when there are too many for 16 px.
    readonly property int count: { rev; let n = 0; for (let i = 0; i < tiles.count; i++) if (!tiles.get(i).gone && tiles.get(i).key !== "sep") n++; return n }
    readonly property int fits: !screen || !count ? 999 : Math.floor(((vert ? screen.height - margins.top : screen.width) - 2 * ((vert ? 0 : 4) + pad) - sepW) / count)
    readonly property int sepW: vert ? 10 : 14      // the line before Downloads
    readonly property int air: vert ? Math.max(-3, Math.min(6, fits - icon)) : fits >= size + 6 ? 6 : 4   // -3: the pictures have a clear edge of their own
    readonly property int icon: vert ? Math.max(16, Math.min(sideSize > 0 ? sideSize : size, fits + 3)) : Math.max(16, Math.min(size, fits - air))
    readonly property int sideTop: Math.max(20, Math.min(72, Math.round((fits + 3) * 1.14)))   // the largest at the sides with every icon on the screen
    readonly property real most: vert ? Math.max(0, count * cell + sepW + 2 * pad - len) : 0
    property real scrolled: 0
    readonly property real scroll: Math.min(scrolled, most)
    onScrollChanged: places.restart()
    function scrollBy(d) { scrolled = Math.max(0, Math.min(most, scroll + d)) }
    function start(total) { return most > 0 ? pad - scroll : (len - total) / 2 }   // where the first icon begins
    readonly property int gap: vert ? 0 : 6         // to the screen edge; at the sides a strip from the menu bar to the bottom
    readonly property int pad: 7
    readonly property int wide: vert ? 3 : 0        // the strip at the sides is a little wider
    readonly property int foot: pad + 4 + wide      // under the icons; 4: room for the dots
    readonly property real stretch: iconD / icon    // at the sides, once the height is used up, the icons get a little wider than high
    readonly property int iconD: vert ? Math.min(sideSize > 0 ? Math.max(sideSize, icon) : Math.round(size * 1.14), Math.round(icon * 1.14)) : icon   // the icon's size away from the edge
    readonly property int pillH: iconD + foot + pad + wide
    anchors { bottom: true; top: vert; left: pos !== "right"; right: pos !== "left" }
    margins.top: vert && s.barVisible ? 28 : 0
    implicitHeight: 190                             // fixed: room for the largest icons and the label
    implicitWidth: 420
    exclusiveZone: vert ? -1 : hiding ? 0 : zone    // -1: over everything, `strut` keeps the place free
    PanelWindow {   // one layer below the menu bar, so dwl gives the bar its full width first
        id: strut
        screen: dock.screen; visible: dock.visible && dock.vert && !dock.hiding
        anchors { top: true; bottom: true; left: dock.pos !== "right"; right: dock.pos === "right" }
        implicitWidth: 1; exclusiveZone: dock.zone; color: "transparent"; mask: Region {}
        WlrLayershell.namespace: "macbar-strut"; WlrLayershell.layer: WlrLayer.Bottom
    }
    property int zone: pillH + gap                  // follows the size once it stands still: every step moves all windows
    Timer { id: settle; interval: 350; onTriggered: dock.save() }
    onPillHChanged: zoneT.restart()
    Timer { id: zoneT; interval: 350; onTriggered: { dock.zone = dock.pillH + dock.gap; places.restart() } }
    color: "transparent"
    WlrLayershell.namespace: "dock"                 // in dwl's glasslayers
    WlrLayershell.layer: WlrLayer.Top
    mask: Region { item: hit }
    Item {   // takes the pointer: the pill down to the screen edge, plus the grown icons while they are grown
        id: hit
        readonly property int up: dock.shown ? dock.pillH + dock.gap + (dock.amp > 0.05 ? dock.iconD * (dock.zoom - 1) : 0) : dock.passage ? 8 : 2
        x: dock.pos === "right" ? dock.width - up : dock.vert ? 0 : pill.x; y: dock.vert ? pill.y : dock.height - up
        width: dock.vert ? up : pill.width; height: dock.vert ? pill.height : up
    }

    // ---------- hiding ----------
    readonly property bool busy: ma.containsMouse || ma.pressed || drop.containsDrag || menu.visible || fan.open || peek.open
    property var look: Theme.panel0
    onShownChanged: if (!shown) peek.open = false
    property bool shown: true
    onBusyChanged: { follow(); hideT.restart(); if (busy && !shown) { look = Theme.look(ox + pill.x, oy + pill.y, pill.width, pill.height); s.look() } }
    readonly property bool hides: hiding || (screen ? s.dwl_.on(screen.name) : s.dwl_).fullscreen   // like macOS, always away beside a full screen window
    onHidesChanged: hideT.restart()
    Timer { id: hideT; running: true; interval: dock.busy ? 120 : 450; onTriggered: dock.shown = !dock.hides || dock.busy }
    property real slide: shown ? 0 : pillH + gap + 4
    Behavior on slide { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    // ---------- apps and windows ----------
    readonly property var terminals: ["st", "st-256color", "spterm", "barpopterm", "spfm"]
    property int entriesRev: 0
    Connections { target: DesktopEntries.applications; function onValuesChanged() { entriesT.restart() } }
    Timer { id: entriesT; interval: 200; running: true; onTriggered: dock.entriesRev++ }
    function keyOf(appId) {
        if (terminals.includes(appId)) return "st";
        const e = DesktopEntries.byId(appId) ?? DesktopEntries.heuristicLookup(appId);
        return e ? e.id : appId;
    }
    readonly property var wins: {                   // app -> its windows
        entriesRev;
        const o = {};
        for (const t of ToplevelManager.toplevels.values) {
            if (!t.appId || t.appId === "barpop") continue;
            const k = keyOf(t.appId); if (!o[k]) o[k] = []; o[k].push(t);
        }
        return o;
    }
    onWinsChanged: syncT.restart()
    onPinsChanged: syncT.restart()
    property var recent: []                         // windows, last used first
    Connections { target: ToplevelManager
        function onActiveToplevelChanged() { const t = ToplevelManager.activeToplevel; if (t) dock.recent = [t].concat(dock.recent.filter(x => x && x !== t)).slice(0, 40) } }
    readonly property string activeKey: { const t = ToplevelManager.activeToplevel; return t && t.activated ? keyOf(t.appId) : "" }

    readonly property var builtin: ({
        "launchpad": { name: "Apps", icon: "view-app-grid" }, "settings": { name: "System Settings", icon: Quickshell.shellDir + "/icons/settings.png" },
        "st": { name: "Terminal", icon: "terminal" }, "downloads": { name: "Downloads", icon: "folder-download" }, "trash": { name: "Trash", icon: "user-trash" } })
    function entry(k) { return builtin[k] ? null : DesktopEntries.byId(k) }
    function nameOf(k) {
        if (k === finder) return "Finder";
        if (builtin[k]) return builtin[k].name;
        const e = entry(k), n = e ? e.name : k.split(".").pop();
        return (n.charAt(0).toUpperCase() + n.slice(1)).replace(/ \(Launcher\)$/, "");
    }
    function iconOf(k) {
        const n = k === finder ? "file-manager" : k === "trash" ? Quickshell.shellDir + (trashCount > 0 ? "/icons/user-trash-full.png" : "/icons/user-trash.png") : builtin[k] ? builtin[k].icon : entry(k)?.icon || k;
        return n.startsWith("/") ? "file://" + n : Quickshell.iconPath(n, "application-x-executable");
    }

    // ---------- actions ----------
    function launch(k, files) {
        if (k === "launchpad") { if (s.appsOpen) s.appsOpen = false; else s.after(() => s.appsOpen = true); return }
        if (k === "settings") { s.ccOpen = !s.ccOpen; return }
        bounce(k);
        if (k === "st") { Quickshell.execDetached(["setsid", "-f", "st"]); return }
        const e = entry(k); if (!e) return;
        if (e.runInTerminal) Quickshell.execDetached(["setsid", "-f", "st", "-e"].concat(e.command, files ?? []));
        else if (files) Quickshell.execDetached({ command: e.command.concat(files), workingDirectory: e.workingDirectory || s.home });
        else e.execute();
    }
    function ordered(k) { const w = wins[k] ?? [], r = t => { const i = recent.indexOf(t); return i < 0 ? 99 : i }; return w.slice().sort((a, b) => r(a) - r(b)) }
    property var tucked: []                         // windows that a click put away: the next click brings these back
    function click(k) { peek.open = false;   // open, or bring to the front; the app in front goes into the Dock, all its windows on this tag
        const w = ordered(k), up = w.filter(t => !t.minimized);
        if (k === "downloads") { fan.open ? fan.close() : fan.show(centre(k) + (vert ? oy : 0)); return }
        if (k === "trash") { Quickshell.execDetached(["nautilus", "--new-window", "trash:///"]); return }
        if (!w.length) launch(k);
        else if (up.some(t => t.activated)) {
            const here = up.filter(t => t.screens.length), go = here.length ? here : up;   // an older dwl does not tell
            tucked = tucked.filter(t => t && t.minimized && !go.includes(t)).concat(go);
            for (const t of go.reverse()) t.minimized = true;    // the front one last: the focus does not jump about
        } else {
            const down = w.filter(t => t.minimized), mine = down.filter(t => tucked.includes(t));
            const all = down.filter(t => !["spterm", "spfm"].includes(t.appId));   // scratchpads have their own keys
            const back = mine.length ? mine : up.length ? [up[0]] : all.length ? all : [w[0]];
            tucked = tucked.filter(t => !back.includes(t));
            for (const t of back.reverse()) t.activate();        // the last used one ends up in front
        }
    }
    function keep(k, on) { pins = on ? pins.concat([k]) : pins.filter(p => p !== k); save() }
    function newWindow(k) {
        const a = entry(k)?.actions.find(x => /new.*window/i.test(x.id + x.name) && !/private/i.test(x.name));
        if (a) a.execute(); else launch(k);
    }
    function short(t) { t = t || "Untitled"; return t.length > 44 ? t.slice(0, 43) + "…" : t }

    // ---------- trash ----------
    readonly property int trashCount: trash.status === FolderListModel.Ready ? trash.count : 0
    FolderListModel { id: trash; folder: "file://" + dock.s.home + "/.local/share/Trash/files"; showHidden: true; showDotAndDotDot: false; showDirs: true }

    // ---------- menus ----------
    property string menuKey: ""
    function menuItems(k) {
        if (k === "") return [];
        if (k === "sep") return [
            { text: hiding ? "Turn Hiding Off" : "Turn Hiding On", action: () => Qt.callLater(s.dock_.setHiding, !hiding) },
            { text: magnify ? "Turn Magnification Off" : "Turn Magnification On", action: () => { magnify = !magnify; save() } },
            { text: "Position on Screen", sub: posItems() },
            { sep: true }, { header: !vert && icon < size ? "Size (limited: all icons must fit)" : "Size" },
            { slider: vert ? (iconD - 16) / (sideTop - 16) * 100 : (size - 28) / 44 * 100, glyph: "\u{F004C}", move: v => resize(vert ? 16 + v / 100 * (sideTop - 16) : 28 + v * 0.44) },
        ].concat(vert ? [{ text: "Fit All Icons", check: sideSize < 0, action: () => { sideSize = sideSize < 0 ? 0 : -1; save() } }] : [], [
            { sep: true }, { text: "Turn Dock Off", action: () => s.deskSwitch("dock", false) } ]);
        if (k === "trash") return [
            { text: "Open", action: () => click(k) }, { sep: true },
            { text: "Empty Trash", disabled: trashCount === 0, sub: [
                { info: "Erase " + trashCount + (trashCount === 1 ? " item" : " items") + " for good? This cannot be undone." },
                { text: "Empty Trash", danger: true, action: () => Quickshell.execDetached(["gio", "trash", "--empty"]) } ] } ];
        if (k === "downloads") return [
            { text: "Open Stack", action: () => fan.show(centre(k) + (vert ? oy : 0)) },
            { text: "Open in Finder", action: () => fan.openFolder() } ];
        const w = wins[k] ?? [], a = [], own = !!builtin[k] && k !== "st";
        for (const t of w) a.push({ text: short(t.title), check: t.activated, right: t.minimized ? "◆" : "", action: () => t.activate() });
        if (w.length) a.push({ sep: true });
        const acts = entry(k)?.actions ?? [];
        if (k === "st") { if (w.length) a.push({ text: "New Window", action: () => launch(k) }) }
        else for (const x of acts) a.push({ text: x.name, action: () => { if (!w.length) bounce(k); x.execute() } });
        if (acts.length || k === "st" && w.length) a.push({ sep: true });
        if (k !== finder) {
            const kept = pins.includes(k);
            a.push({ text: "Options", sub: [{ text: "Keep in Dock", check: kept, action: () => keep(k, !kept) }, { sep: true }, { header: "Position on Screen" }].concat(posItems()) }, { sep: true });
        }
        if (!w.length) a.push({ text: "Open", action: () => launch(k) });
        else a.push(
            { text: "Show All Windows", disabled: !w.some(t => t.minimized), action: () => { for (const t of w) if (t.minimized) t.activate() } },
            { text: "Hide", disabled: w.every(t => t.minimized), action: () => { for (const t of w) if (!t.minimized) t.minimized = true } },
            { text: "Quit", action: () => { for (const t of w) t.close() } });
        return a;
    }
    // ---------- the windows of the icon under the pointer ----------
    readonly property string restKey: ma.containsMouse && !ma.pressed && dragKey === "" && !menu.visible && !fan.open && hoverI >= 0 && hoverI < tiles.count ? tiles.get(hoverI).key : ""
    function worth(k) { const w = wins[k] ?? []; return w.length > 1 || w.some(t => t.minimized) }
    onRestKeyChanged: { if (restKey !== "" && restKey === peek.key && peek.open) awayT.stop(); else if (restKey !== "" && worth(restKey)) { awayT.stop(); peekT.interval = peek.open ? 90 : 320; peekT.restart() } else { peekT.stop(); awayT.restart() } }
    function peekAt(k) { if (!worth(k)) return; const c = centre(k); peek.key = k; peek.cx = c; shown = true; peek.open = true }
    Timer { id: peekT; onTriggered: if (dock.restKey !== "") dock.peekAt(dock.restKey) }
    Timer { id: awayT; interval: 260; onTriggered: if (!peek.hovered && dock.restKey !== peek.key) peek.open = false }
    Connections { target: dock.s; function onPanelOpenChanged() { if (dock.s.panelOpen) peek.open = false } }
    DockPeek { id: peek; dock: dock; screen: dock.screen; onHoveredChanged: if (hovered) awayT.stop(); else awayT.restart() }

    function openMenu(k, x) { fan.close(); peek.open = false; menuKey = k; menu.cx = x; menu.visible = true }
    function closeAll() { menu.visible = false; fan.close() }
    MacMenu {
        id: menu
        property real cx: 0
        screen: dock.screen
        bar: QtObject { readonly property real height: 28; function stepMenu(dir) {} }
        menuWidth: 200
        items: dock.menuItems(dock.menuKey)
        readonly property real off: dock.pillH + dock.gap + 6
        wantX: dock.pos === "left" ? off : dock.pos === "right" ? screen.width - off - implicitWidth : cx - implicitWidth / 2
        ay: dock.vert ? Math.max(34, Math.min(screen.height - implicitHeight - 6, dock.oy + cx - implicitHeight / 2)) : screen.height - off - implicitHeight
        onDismissed: dock.menuKey = ""
    }
    PanelWindow {   // a click anywhere else closes the menu or the stack
        screen: dock.screen; visible: menu.visible || fan.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: dock.closeAll() }
    }
    DockFan { id: fan; screen: dock.screen; s: dock.s; edge: dock.pillH + dock.gap; pos: dock.pos }

    // ---------- tiles ----------
    // Rows are changed in place, so an icon keeps its item (and its animation) while others come and go.
    ListModel { id: tiles }                         // { key, gone }
    Timer { id: syncT; interval: 40; onTriggered: dock.sync() }
    property int rev: 0
    property bool ready: false                      // the first icons appear at once, later ones grow in
    function find(k) { for (let i = 0; i < tiles.count; i++) if (tiles.get(i).key === k) return i; return -1 }
    function sync() {
        if (dragKey !== "") return;
        const want = [finder].concat(pins.filter(k => k !== finder && (builtin[k] || entry(k) || wins[k])));
        for (const k in wins) if (!want.includes(k)) want.push(k);
        want.push("sep", "downloads", "trash");
        for (let i = 0; i < tiles.count; i++) { const g = !want.includes(tiles.get(i).key); if (tiles.get(i).gone !== g) tiles.setProperty(i, "gone", g) }
        let at = 0;
        for (const k of want) {
            while (at < tiles.count && tiles.get(at).gone) at++;
            const i = find(k);
            if (i < 0) tiles.insert(at, { key: k, gone: false }); else if (i !== at) move(i, at);
            at++;
        }
        rev++; if (tiles.count > 3) readyT.start(); tellPlaces(); places.restart();
    }
    Timer { id: readyT; interval: 300; onTriggered: dock.ready = true }
    function dropGone() { for (let i = tiles.count - 1; i >= 0; i--) { const it = rep.itemAt(i); if (tiles.get(i).gone && it && it.grow <= 0.01) tiles.remove(i) } rev++ }
    function move(from, to) {   // the others glide to their new places
        const old = {};
        for (let i = 0; i < rep.count; i++) { const it = rep.itemAt(i); if (it) old[it.key] = it.at }
        tiles.move(from, to, 1); rev++;
        for (let i = 0; i < rep.count; i++) { const it = rep.itemAt(i); if (it && it.key !== dragKey && old[it.key] !== undefined) it.glide(old[it.key] - it.at) }
    }

    // Places. Magnification is a bell around the pointer, measured on the icons at rest; the spot under the
    // pointer stays where it is, so nothing runs away from the mouse.
    property real mx: 0
    readonly property bool wantBig: magnify && dragKey === "" && !menu.visible && !fan.open && shown && (ma.containsMouse || drop.containsDrag)
    property real amp: wantBig ? 1 : 0
    Behavior on amp { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
    readonly property real cell: icon + air
    function restW(k) { return k === "sep" ? sepW : cell }
    readonly property var geo: {
        rev;
        const n = rep.count, w = [], sc = [], x = [];
        let total = 0;
        for (let i = 0; i < n; i++) { const it = rep.itemAt(i); const v = it ? restW(it.key) * it.grow : 0; w.push(v); total += v }
        const left0 = start(total), range = 2.6 * cell;
        let at = left0, big = 0, under = 0;
        for (let i = 0; i < n; i++) {
            const d = Math.abs(mx - at - w[i] / 2), it = rep.itemAt(i);
            const k = it && it.key !== "sep" && d < range ? 1 + (zoom - 1) * amp * (0.5 + 0.5 * Math.cos(Math.PI * d / range)) : 1;
            sc.push(k); x.push(big);
            under += Math.max(0, Math.min(1, (mx - at) / Math.max(1, w[i]))) * w[i] * k;
            at += w[i]; big += w[i] * k;
        }
        const m = Math.max(left0, Math.min(left0 + total, mx));
        if (vert && most <= 0) {   // grow only as far as the first and last icon stay on the screen
            const a = under - (m - left0), b = big - under - (left0 + total - m);   // how far each end moves out
            const q = Math.min(1, a > 0 ? Math.max(0, left0 + 2) / a : 1, b > 0 ? Math.max(0, len + 2 - left0 - total) / b : 1);
            if (q < 1) {
                big = 0;
                for (let i = 0; i < n; i++) { sc[i] = 1 + (sc[i] - 1) * q; x[i] = big; big += w[i] * sc[i] }
                under = m - left0 + a * q;
            }
        }
        const left = m - under;
        return { x: x.map(v => v + left), s: sc, w: w, left: left, total: big };
    }
    function tileAt(px) { for (let i = 0; i < geo.x.length; i++) if (px >= geo.x[i] && px < geo.x[i] + geo.w[i] * geo.s[i]) return i; return -1 }
    function centre(k) { const i = find(k); return i < 0 ? len / 2 : geo.x[i] + geo.w[i] * geo.s[i] / 2 }
    readonly property int hoverI: ma.containsMouse || drop.containsDrag ? tileAt(mx) : -1
    function bounce(k) { const it = rep.itemAt(find(k)); if (it) it.startBounce() }

    // tell dwl where the icons are (at rest). sync() does it at once: a window minimised right after it opened
    // must find its icon, or the genie goes to the middle. The timer repeats it once the Dock has settled.
    Timer { id: places; interval: 450; onTriggered: { const at = dock.tellPlaces(); if (dock.screen === Quickshell.screens[0]) dock.remember(at) } }
    // several Docks: each tells only for the windows on its display; a minimised one keeps the place it went to
    function mine(t) { return s.docks.length < 2 || t.screens.some(d => d.name === dock.screen.name) }
    readonly property string where: { if (s.docks.length < 2) return ""; let r = ""; for (const t of ToplevelManager.toplevels.values) r += t.screens.map(d => d.name).join("+") + ","; return r }
    onWhereChanged: Qt.callLater(tellPlaces)
    function tellPlaces() {
        if (!dock.screen) return {};
        let total = 0; for (let i = 0; i < tiles.count; i++) if (!tiles.get(i).gone) total += dock.restW(tiles.get(i).key);
        let x = dock.start(total); const at = {};
        for (let i = 0; i < tiles.count; i++) {
            const k = tiles.get(i).key; if (tiles.get(i).gone) continue;
            const d = dock.iconD + (dock.hiding ? 0 : dock.gap + dock.foot), a = Math.round(Math.max(0, Math.min(dock.len - dock.icon, x + dock.air / 2))), w = dock.wins[k] ?? [];
            const px = dock.pos === "left" ? d - dock.iconD : dock.pos === "right" ? dock.width - d : a, py = dock.vert ? a : dock.height - d;
            for (const t of w) if (dock.mine(t)) t.setRectangle(dock, Qt.rect(px, py, dock.iconD, dock.icon));
            at[k] = [dock.screen.x + dock.ox + px, dock.screen.y + dock.oy + py];
            x += dock.restW(k);
        }
        return at;
    }
    // The same places in a file, for the seconds after the next login when this Dock is not up yet (dwl: dockplace()).
    // One line per window name, "x y w h appid"; an app that is not in the Dock now keeps its last place.
    FileView { id: memo; path: dock.s.stateDir + "places"; printErrors: false; blockLoading: true }
    property var saved: null
    function remember(at) {
        if (width < 200 || !ready) return;          // not laid out yet
        if (saved === null) saved = memo.text() ?? "";
        const o = {}, put = (id, k) => { if (id && !id.includes("\n") && at[k]) o[id] = at[k].join(" ") + " " + iconD + " " + icon };
        for (const l of saved.split("\n")) { const m = l.match(/^(-?\d+ -?\d+ \d+ \d+) (.+)$/); if (m) { o[m[2]] = m[1]; put(m[2], keyOf(m[2])) } }
        for (const k in at) if (!builtin[k] && k !== "sep") { put(entry(k)?.startupClass, k); put(k, k) }
        for (const id of terminals) put(id, "st");
        for (const k in wins) for (const t of wins[k]) put(t.appId, k);
        const t = Object.keys(o).map(id => o[id] + " " + id + "\n").join("");
        if (t !== saved) { saved = t; memo.setText(t) }
    }
    onLenChanged: places.restart()

    // ---------- pictures ----------
    Item {
        id: body
        width: parent.width; height: parent.height
        transform: Translate { x: dock.pos === "left" ? -dock.slide : dock.pos === "right" ? dock.slide : 0; y: dock.vert ? 0 : dock.slide }
        visible: dock.slide < dock.pillH + dock.gap + 3
        GlassSlab {
            id: pill
            readonly property int a: dock.vert ? 0 : Math.round(dock.geo.left - dock.pad)
            readonly property int l: dock.vert ? dock.len : Math.round(dock.geo.total + 2 * dock.pad)
            x: dock.pos === "left" ? dock.gap : dock.pos === "right" ? parent.width - dock.gap - dock.pillH : a
            y: dock.vert ? a : parent.height - dock.gap - dock.pillH
            width: dock.vert ? dock.pillH : l; height: dock.vert ? l : dock.pillH
            cornerR: dock.vert ? 0 : Math.round(dock.pillH * 0.36); look: dock.look; bezel: 9
        }
        Repeater {
            id: rep; model: tiles
            delegate: Item {
                id: tile
                required property int index
                required property string key
                required property bool gone
                readonly property bool sep: key === "sep"
                readonly property bool dragged: dock.dragKey === key
                property real grow: 0
                Component.onCompleted: { if (dock.ready) growA.start(); else grow = 1 }
                NumberAnimation { id: growA; target: tile; property: "grow"; to: 1; duration: 280; easing.type: Easing.InOutCubic
                    onFinished: { if (tile.gone) Qt.callLater(dock.dropGone) } }
                onGoneChanged: { growA.stop(); growA.to = gone ? 0 : 1; growA.start() }   // set here: a binding would come too late
                property real off: 0
                NumberAnimation { id: offA; target: tile; property: "off"; to: 0; duration: 240; easing.type: Easing.OutCubic }
                function glide(d) { offA.stop(); off += d; offA.start() }
                readonly property real zoom: dock.geo.s[index] ?? 1
                readonly property real side: dock.icon * zoom * Math.min(1, grow)
                readonly property real at: dock.geo.x[index] ?? 0      // along the Dock
                readonly property real ext: (dock.geo.w[index] ?? 0) * zoom
                x: dock.vert ? 0 : at; y: dock.vert ? at : 0
                width: dock.vert ? body.width : ext; height: dock.vert ? ext : body.height
                function fromEdge(d, l) { return dock.pos === "left" ? d : (dock.vert ? body.width : body.height) - d - l }   // d from the screen edge, l long

                // opening: hops until the first window is there
                property int before: 0
                property real hop: 0
                function startBounce() { before = (dock.wins[key] ?? []).length; hopEnd.restart(); if (!hopA.running) hopA.start() }
                readonly property int count: (dock.wins[key] ?? []).length
                onCountChanged: if (count > before) hopEnd.stop()
                Timer { id: hopEnd; interval: 12000 }
                SequentialAnimation { id: hopA
                    NumberAnimation { target: tile; property: "hop"; to: dock.icon * 0.55; duration: 300; easing.type: Easing.OutQuad }
                    NumberAnimation { target: tile; property: "hop"; to: 0; duration: 300; easing.type: Easing.InQuad }
                    onFinished: if (hopEnd.running) hopA.start()
                }

                Rectangle {
                    visible: tile.sep
                    readonly property real mid: Math.round((tile.ext - 1) / 2)
                    readonly property real across: tile.fromEdge(dock.gap + dock.foot + 2, dock.iconD - 6)
                    x: dock.vert ? across : mid; y: dock.vert ? mid : across
                    width: dock.vert ? dock.iconD - 6 : 1; height: dock.vert ? 1 : dock.icon - 6
                    color: dock.look.press
                }
                Image {
                    id: pic
                    visible: !tile.sep
                    width: tile.side * dock.stretch; height: tile.side; opacity: tile.dragged && dock.dragOut ? 0.6 : Math.min(1, tile.grow * 1.5)
                    readonly property real rest: tile.fromEdge(dock.gap + dock.foot + (tile.dragged ? 0 : tile.hop), width)
                    readonly property real mid: tile.dragged ? dock.along(Qt.point(ma.mouseX, ma.mouseY)) - tile.at - height / 2 : (tile.ext - height) / 2 + tile.off
                    x: !dock.vert ? mid : !tile.dragged ? rest : dock.pos === "left" ? Math.max(rest, ma.mouseX - width / 2) : Math.min(rest, ma.mouseX - width / 2)
                    y: dock.vert ? mid : tile.dragged ? Math.max(34, Math.min(ma.mouseY - height / 2, rest)) : rest
                    source: tile.sep ? "" : (dock.entriesRev, dock.iconOf(tile.key))
                    sourceSize: Qt.size(128, 128); smooth: true; mipmap: true; asynchronous: true
                    layer.enabled: dock.pressKey === tile.key && !tile.dragged || drop.containsDrag && dock.hoverI === tile.index
                    layer.effect: MultiEffect { brightness: -0.28 }
                }
                Rectangle {   // running
                    visible: tile.count > 0; width: 4; height: 4; radius: 2
                    readonly property real mid: (tile.ext - 4) / 2 + tile.off
                    readonly property real across: tile.fromEdge(dock.gap + 3, 4)
                    x: dock.vert ? across : mid; y: dock.vert ? mid : across
                    color: dock.look.ink; opacity: tile.key === dock.activeKey ? 1 : 0.6
                }
            }
        }
        Item {   // name of the icon under the pointer
            id: label
            readonly property int i: dock.dragKey !== "" ? (dock.dragOut ? dock.find(dock.dragKey) : -1) : dock.hoverI
            readonly property string key: i >= 0 && i < tiles.count ? tiles.get(i).key : ""
            readonly property var look: Theme.look(dock.ox + x, dock.oy + y, width, height)
            visible: key !== "" && key !== "sep" && !peek.open && !menu.visible && !fan.open && dock.shown
            width: lt.implicitWidth + 22; height: 26
            readonly property real c: dock.dragOut ? dock.along(Qt.point(ma.mouseX, ma.mouseY)) : i >= 0 ? (dock.geo.x[i] ?? 0) + dock.geo.w[i] * dock.geo.s[i] / 2 : 0
            readonly property real off: dock.gap + dock.foot + dock.iconD * (dock.geo.s[i] ?? 1) + 9   // beyond the icon
            x: Math.round(Math.max(4, Math.min(parent.width - width - 4, !dock.vert ? c - width / 2 : dock.dragOut ? ma.mouseX - width / 2 : dock.pos === "left" ? off : parent.width - off - width)))
            y: Math.round(dock.vert ? Math.max(4, Math.min(parent.height - height - 4, dock.dragOut ? c - dock.icon / 2 - height - 8 : c - height / 2)) : dock.dragOut ? 4 : parent.height - off - height)
            GlassSlab { anchors.fill: parent; cornerR: 13; look: label.look; bezel: 5 }
            Text { id: lt; anchors.centerIn: parent; text: dock.dragOut ? "Remove" : label.key ? dock.nameOf(label.key) : ""
                color: label.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium }
        }
    }

    // ---------- pointer ----------
    property string pressKey: ""
    property string dragKey: ""
    readonly property bool dragOut: dragKey !== "" && pins.includes(dragKey) && depth(Qt.point(ma.mouseX, ma.mouseY)) > gap + pillH + 40
    MouseArea {
        id: ma
        anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        property real px: 0
        property real py: 0
        property int size0: 0
        property bool held: false
        onPositionChanged: e => {
            dock.mx = dock.along(e);
            if (!(pressedButtons & Qt.LeftButton) || dock.pressKey === "" || held) return;
            if (dock.pressKey === "sep") { holdT.stop(); dock.resize(size0 + dock.depth(e) - dock.depth(Qt.point(px, py))); return }   // the line resizes the Dock
            if (dock.dragKey === "" && Math.hypot(e.x - px, e.y - py) > 8) {
                holdT.stop();
                if (![dock.finder, "downloads", "trash"].includes(dock.pressKey)) dock.dragKey = dock.pressKey;
            }
            if (dock.dragKey !== "" && !dock.dragOut) {
                const from = dock.find(dock.dragKey), to = Math.max(1, Math.min(dock.find("sep") - 1, dock.tileAt(dock.along(e))));
                if (dock.tileAt(dock.along(e)) >= 0 && to !== from) dock.move(from, to);
            }
        }
        onWheel: e => { if (dock.most > 0) dock.scrollBy(-(e.angleDelta.y % 120 === 0 ? e.angleDelta.y / 120 * dock.cell * 1.5 : e.pixelDelta.y)) }
        Timer { running: dock.dragKey !== "" && dock.most > 0 && !dock.dragOut; interval: 16; repeat: true
            onTriggered: { const a = dock.along(Qt.point(ma.mouseX, ma.mouseY)); if (a < dock.cell) dock.scrollBy(-6); else if (a > dock.len - dock.cell) dock.scrollBy(6) } }
        onEntered: dock.mx = dock.along(Qt.point(mouseX, mouseY))
        onPressed: e => {
            held = false; px = e.x; py = e.y; size0 = dock.vert ? dock.iconD : dock.icon; dock.mx = dock.along(e);
            const i = dock.tileAt(dock.along(e)), k = i < 0 ? "sep" : tiles.get(i).key;
            if (e.button === Qt.RightButton) { dock.openMenu(k, i < 0 ? dock.along(e) : dock.centre(k)); return }
            if (e.button === Qt.MiddleButton) { if (i > -1 && !["sep", "downloads", "trash"].includes(k)) dock.newWindow(k); return }
            dock.pressKey = i < 0 ? "" : k;
            if (i >= 0 && k !== "sep") holdT.restart();
        }
        onReleased: e => {
            if (e.button !== Qt.LeftButton) return;
            holdT.stop();
            const k = dock.pressKey, drag = dock.dragKey, out = dock.dragOut; dock.pressKey = "";
            if (drag !== "") {
                const l = [];
                for (let i = 0; i < tiles.count; i++) { const t = tiles.get(i).key; if (t === "sep") break; if (t !== dock.finder && !tiles.get(i).gone && (dock.pins.includes(t) || t === drag)) l.push(t) }
                dock.dragKey = "";
                dock.pins = out ? l.filter(t => t !== drag) : l; dock.save(); syncT.restart();
            } else if (!held && k !== "" && k !== "sep" && dock.tileAt(dock.along(e)) === dock.find(k)) dock.click(k);
        }
        onCanceled: { holdT.stop(); dock.pressKey = ""; dock.dragKey = ""; syncT.restart() }
        Timer { id: holdT; interval: 500; onTriggered: { ma.held = true; const k = dock.pressKey; dock.pressKey = ""; dock.openMenu(k, dock.centre(k)) } }
    }
    DropArea {   // files: onto an app to open them, onto the Trash to throw them away
        id: drop
        anchors.fill: parent
        onPositionChanged: e => dock.mx = dock.along(e)
        onDropped: e => {
            const app = e.formats.includes("application/x-macbar-app") ? e.getDataAsString("application/x-macbar-app") : "";   // from Spotlight
            if (app) { if (dock.entry(app) && !dock.pins.includes(app)) dock.keep(app, true); e.accept(Qt.CopyAction); return }
            const own = e.formats.includes("application/x-macbar-file") ? e.getDataAsString("application/x-macbar-file") : "";
            const f = own ? [own] : (e.urls ?? []).map(String).filter(u => u.startsWith("file://")).map(u => decodeURIComponent(u.slice(7)));
            const i = dock.tileAt(dock.along(e)), k = i < 0 ? "" : tiles.get(i).key;
            if (!f.length || ["", "sep", "launchpad", "settings", "downloads", "st"].includes(k)) return;
            if (k === "trash") Quickshell.execDetached(["gio", "trash", "--"].concat(f)); else dock.launch(k, f);
            e.accept(Qt.CopyAction);   // never "move": the source must not delete anything itself
        }
    }
}

