import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris

// Control Center, macOS Tahoe layout: separate glass modules on a grid of four square cells.
// Edit Controls adds, removes and (by dragging) reorders modules; the choice is kept in stateFile.
Scope {
    id: cc
    property var bar
    property var s
    property var screen
    readonly property bool open: s.ccOpen && screen === s.screenNow
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null
    property bool editing: false
    function detail(name) { if (!editing) bar.openMenuAt(name, bar.width - 300) }   // that module's menu replaces the panel
    function leave(cmd) { s.ccOpen = false; s.run(cmd) }
    onOpenChanged: {
        if (open) { Theme.panel = Theme.look(screen.width - 336, 32, 328, 420); s.light_.refresh(); s.wifi_.refresh(); bar.refreshPower() }
        else editing = false
    }

    // ---------- modules: size in cells, name and icon for the gallery ----------
    readonly property var reg: ({
        wifi:    { w: 2, h: 1, t: "Wi‑Fi",        g: "\u{F05A9}", c: wifiC },
        media:   { w: 2, h: 2, t: "Now Playing",  g: "\u{F075A}", c: mediaC },
        bt:      { w: 2, h: 1, t: "Bluetooth",    g: "\u{F00AF}", c: btC },
        air:     { w: 2, h: 1, t: "Airplane",     g: "\u{F001D}", c: airC },
        low:     { w: 1, h: 1, t: "Low Power",    g: "\u{F032A}", c: lowC },
        lock:    { w: 1, h: 1, t: "Lock",         g: "\u{F033E}", c: lockC },
        kb:      { w: 1, h: 1, t: "Input Source", g: "\u{F030C}", c: kbC },
        power:   { w: 1, h: 1, t: "Power",        g: "\u{F0425}", c: powerC },
        focus:   { w: 2, h: 1, t: "Focus",        g: "\u{F0594}", c: focusC },
        display: { w: 4, h: 1, t: "Display",      g: "\u{F00E0}", c: displayC },
        sound:   { w: 4, h: 1, t: "Sound",        g: "\u{F057E}", c: soundC },
        battery: { w: 2, h: 1, t: "Battery",      g: "\u{F0079}", c: batteryC },
        mic:     { w: 1, h: 1, t: "Microphone",   g: "\u{F036C}", c: micC },
        night:   { w: 1, h: 1, t: "Night Shift",  g: "\u{F0F61}", c: nightC },
        rec:     { w: 1, h: 1, t: "Record Screen", g: "\u{F044A}", c: recC },
        inkpane: { w: 1, h: 1, t: "Inkpane",      g: "\u{F03EB}", c: inkC },
        shot:    { w: 1, h: 1, t: "Screenshot",   g: "\u{F0489}", c: shotC },
        sleep:   { w: 1, h: 1, t: "Sleep",        g: "\u{F04B2}", c: sleepC }
    })
    readonly property var defaults: ["wifi", "media", "bt", "air", "low", "lock", "kb", "power", "focus", "night", "rec", "display", "sound"]
    ListModel { id: used }
    property var pos: ({})
    property int rowsN: 0
    readonly property real gap: 12
    readonly property real cell: 66
    function ids() { const a = []; for (let i = 0; i < used.count; i++) a.push(used.get(i).cid); return a }
    function fill(list) { used.clear(); for (const id of list) if (reg[id]) used.append({ cid: id }); pack() }
    function pack() {   // every module takes the first place where it fits
        const busy = {}, p = {}; let n = 0;
        for (const id of ids()) {
            const d = reg[id];
            search: for (let r = 0; ; r++) for (let c = 0; c + d.w <= 4; c++) {
                let ok = true;
                for (let y = r; y < r + d.h; y++) for (let x = c; x < c + d.w; x++) if (busy[y * 4 + x]) ok = false;
                if (!ok) continue;
                for (let y = r; y < r + d.h; y++) for (let x = c; x < c + d.w; x++) busy[y * 4 + x] = 1;
                p[id] = { x: c * (cell + gap), y: r * (cell + gap), w: d.w * (cell + gap) - gap, h: d.h * (cell + gap) - gap };
                n = Math.max(n, r + d.h); break search;
            }
        }
        pos = p; rowsN = n;
    }
    function save() { store.setText(JSON.stringify(ids())) }
    function add(id) { used.append({ cid: id }); pack(); save() }
    function drop(i) { used.remove(i); pack(); save() }
    FileView {
        id: store; path: cc.s.stateDir + "controls.json"; printErrors: false; blockLoading: true
        onLoaded: { let l; try { l = JSON.parse(text()) } catch (e) {} cc.fill(Array.isArray(l) && l.length ? l : cc.defaults) }
        onLoadFailed: cc.fill(cc.defaults)
    }

    // ---------- the modules ----------
    Component { id: wifiC; CcTile {
        glyph: cc.reg.wifi.g; title: "Wi‑Fi"; on: cc.s.wifiOn
        sub: cc.s.wifi_.cls === "connected" ? cc.s.wifi_.text : on ? "Not Connected" : "Off"
        onDot: () => cc.s.setWifi(!cc.s.wifiOn)
        onLeft: () => cc.detail("wifi"); onRight: () => cc.detail("wifi") } }
    Component { id: btC; CcTile {
        glyph: cc.reg.bt.g; title: "Bluetooth"; on: cc.s.btOn
        sub: cc.s.btBusy ? "…" : on ? cc.s.bt_.text || "On" : "Off"
        onDot: () => cc.s.setBt(!cc.s.btOn)
        onLeft: () => cc.detail("bt"); onRight: () => cc.detail("bt") } }
    Component { id: airC; CcTile {
        glyph: cc.reg.air.g; title: "Airplane"; on: cc.s.airplane; sub: on ? "On" : "Off"
        onDot: () => cc.s.setAirplane(!cc.s.airplane); onLeft: onDot } }
    Component { id: focusC; CcTile {
        glyph: cc.reg.focus.g; title: "Focus"; on: cc.s.focusOn; sub: on ? "On" : ""
        onDot: () => cc.s.setFocus(!cc.s.focusOn); onLeft: onDot } }
    Component { id: batteryC; CcTile {
        glyph: cc.bar.filling ? "\u{F0084}" : cc.reg.battery.g; title: "Battery"; on: cc.bar.filling
        sub: cc.bar.batPct + "%" + (cc.bar.filling ? " · Charging" : cc.bar.charging ? " · AC" : "")
        onLeft: () => cc.detail("battery") } }
    Component { id: lowC; CcRound { glyph: cc.reg.low.g; on: cc.bar.lowPower
        onLeft: () => cc.bar.setSaver(!cc.bar.pw.saver); onRight: () => cc.detail("battery") } }
    Component { id: lockC; CcRound { glyph: cc.reg.lock.g; onLeft: () => cc.leave(cc.s.sc + "lock.sh") } }
    Component { id: kbC; CcRound { label: cc.bar.kbText === "us" ? "US" : "AR"
        onLeft: () => cc.s.run(cc.s.sc + "toggle-layout.sh"); onRight: () => cc.detail("kb") } }
    Component { id: powerC; CcRound { glyph: cc.reg.power.g; onLeft: () => cc.detail("power") } }
    Component { id: sleepC; CcRound { glyph: cc.reg.sleep.g; onLeft: () => cc.leave("systemctl suspend") } }
    Component { id: micC; CcRound { glyph: cc.bar.micMuted ? "\u{F036D}" : cc.reg.mic.g; on: cc.bar.micOn; onLeft: () => cc.detail("mic") } }
    Component { id: inkC; CcRound { glyph: cc.reg.inkpane.g
        onLeft: () => cc.leave(cc.s.sc + "inkpane-ctl.sh toggle"); onRight: () => cc.detail("inkpane") } }
    Component { id: nightC; CcRound { glyph: "\u{F0F61}"; on: cc.s.nightOn; onLeft: () => cc.s.setNight(!cc.s.nightOn); onRight: () => cc.detail("display") } }
    Component { id: recC; CcRound { glyph: cc.reg.rec.g; on: cc.bar.recOn; onLeft: () => cc.leave("sleep .4; " + cc.s.sc + "record") } }
    Component { id: shotC; CcRound { glyph: cc.reg.shot.g; onLeft: () => cc.leave("sleep .4; " + cc.s.sc + "shot-area") } }
    Component { id: displayC; CcSlider { title: "Display"; glyph: "\u{F00DF}"; glyphRight: "\u{F00E0}"
        value: +cc.s.light_.text || 0; onMoved: v => cc.s.setLight(v); onOpen: () => cc.detail("display") } }
    Component { id: soundC; CcSlider { title: "Sound"; glyph: "\u{F057F}"; glyphRight: "\u{F057E}"
        value: cc.s.volMuted ? 0 : cc.s.volPct; onMoved: v => cc.s.setVol(Math.round(v)); onOpen: () => cc.detail("sound") } }
    Component { id: mediaC; Item {
        GlassSlab { anchors.fill: parent; cornerR: 30; look: Theme.panel }
        Item {
            visible: cc.player !== null; anchors { fill: parent; margins: 14 }
            Rectangle {
                id: art; width: 46; height: 34; radius: 6; clip: true; color: Qt.rgba(1, 1, 1, 0.2)
                Image { anchors.fill: parent; source: cc.player?.trackArtUrl ?? ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(92, 68) }
            }
            Column {
                y: art.height + 8; width: parent.width
                Text { width: parent.width; elide: Text.ElideRight; text: cc.player?.trackTitle || cc.player?.identity || ""; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
                Text { width: parent.width; elide: Text.ElideRight; text: cc.player?.trackArtist || cc.player?.identity || ""; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11 }
            }
            Row {
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } spacing: 8
                Repeater {
                    model: 3   // fixed, so a track change does not rebuild the buttons
                    delegate: Item {
                        required property int index
                        width: 34; height: 28
                        Text { anchors.centerIn: parent; text: ["\u{F04AE}", cc.player?.isPlaying ? "\u{F03E4}" : "\u{F040A}", "\u{F04AD}"][index]; color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 22; scale: pm.pressed ? 0.85 : 1 }
                        MouseArea { id: pm; anchors.fill: parent; onClicked: { const p = cc.player; if (!p) return; if (index === 0) p.previous(); else if (index === 1) p.togglePlaying(); else p.next() } }
                    }
                }
            }
        }
        Column {
            visible: cc.player === null; anchors.centerIn: parent; spacing: 4
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "\u{F075A}"; color: Theme.panel.dim; font.family: Theme.sym; font.pixelSize: 30 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Not Playing"; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold }
        }
    } }

    // ---------- windows ----------
    PanelWindow {   // closes the panel on any click outside
        screen: cc.screen; visible: cc.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        margins.top: cc.bar.height
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: cc.s.ccOpen = false }
    }
    PanelWindow {
        screen: cc.screen; visible: cc.open
        anchors { top: true; right: true }
        margins { top: cc.bar.height + 4; right: 8 }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 4 * cc.cell + 3 * cc.gap + 16; implicitHeight: col.implicitHeight + 16
        color: "transparent"
        WlrLayershell.namespace: "rofi"   // in dwl's glasslayers: gets the blurred wallpaper
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Item {
            id: panel; anchors.fill: parent
            // no animation here: dwl slides and fades the panel, see Widgets.qml
            focus: true
            Keys.onEscapePressed: if (cc.editing) cc.editing = false; else cc.s.ccOpen = false
            MouseArea { anchors.fill: parent; onPressed: if (!cc.editing) cc.s.ccOpen = false }   // the space between modules

            Column {
                id: col; x: 8; y: 8; width: parent.width - 16; spacing: cc.gap

                Pill {   // who is using the microphone or the screen, like macOS shows it above the modules
                    visible: cc.bar.micOn || cc.bar.recOn; anchors.horizontalCenter: parent.horizontalCenter
                    glyph: cc.bar.micOn ? "\u{F036C}" : "\u{F044A}"; dot: cc.bar.micOn ? Theme.orange : Theme.red
                    text: cc.bar.micOn ? cc.s.mic_.tip.replace(/^Mic in use: /, "") : "Screen Recording"
                    onClicked: cc.detail(cc.bar.micOn ? "mic" : "rec")
                }
                Item {
                    id: grid; width: parent.width; height: cc.rowsN * (cc.cell + cc.gap) - cc.gap
                    Repeater {
                        model: used
                        delegate: Item {
                            id: mod
                            required property int index
                            required property string cid
                            readonly property var p: cc.pos[cid] ?? ({ x: 0, y: 0, w: 0, h: 0 })
                            property bool dragged: false
                            property point at          // pointer in the grid while dragging
                            property point grab        // where the module was picked up
                            x: p.x; y: p.y; width: p.w; height: p.h; z: dragged ? 5 : 0
                            Behavior on x { enabled: cc.editing; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on y { enabled: cc.editing; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Item {
                                width: parent.width; height: parent.height
                                x: mod.dragged ? mod.at.x - mod.grab.x - mod.x : 0
                                y: mod.dragged ? mod.at.y - mod.grab.y - mod.y : 0
                                scale: mod.dragged ? 1.04 : cc.editing ? 0.96 : 1
                                Behavior on scale { NumberAnimation { duration: 140 } }
                                Loader { anchors.fill: parent; sourceComponent: cc.reg[mod.cid].c }
                                MouseArea {   // while editing: drag to move, the module itself does nothing
                                    anchors.fill: parent; visible: cc.editing; preventStealing: true; hoverEnabled: true
                                    property string over: ""
                                    onPressed: m => { mod.grab = Qt.point(m.x, m.y); mod.at = mapToItem(grid, m.x, m.y); over = ""; mod.dragged = true }
                                    onReleased: { mod.dragged = false; cc.save() }
                                    onCanceled: mod.dragged = false
                                    onPositionChanged: m => {
                                        if (!mod.dragged) return;
                                        const q = mapToItem(grid, m.x, m.y); mod.at = q;
                                        const l = cc.ids();
                                        const hit = l.find(id => { const r = cc.pos[id]; return q.x >= r.x && q.x < r.x + r.w && q.y >= r.y && q.y < r.y + r.h }) ?? "";
                                        if (hit === over) return;   // one move per module entered, so sizes cannot flip-flop
                                        over = hit;
                                        if (hit !== "" && hit !== mod.cid) { used.move(mod.index, l.indexOf(hit), 1); cc.pack() }
                                    }
                                }
                                Rectangle {
                                    visible: cc.editing; x: -5; y: -5; width: 20; height: 20; radius: 10
                                    color: rm.containsMouse ? Theme.red : "#d0d0d4"
                                    Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: rm.containsMouse ? "#ffffff" : "#303034" }
                                    MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; onClicked: cc.drop(mod.index) }
                                }
                            }
                        }
                    }
                }
                Flow {   // gallery of the modules that are not shown
                    visible: cc.editing; width: parent.width; spacing: 8
                    Repeater {
                        model: cc.editing ? Object.keys(cc.reg).filter(id => !(id in cc.pos)) : []
                        delegate: Pill { required property string modelData
                            glyph: cc.reg[modelData].g; text: cc.reg[modelData].t + "  +"; onClicked: cc.add(modelData) }
                    }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                    Pill { visible: cc.editing; text: "Reset"; onClicked: { cc.fill(cc.defaults); cc.save() } }
                    Pill { text: cc.editing ? "Done" : "Edit Controls"; onClicked: cc.editing = !cc.editing }
                }
            }
        }
    }
}
