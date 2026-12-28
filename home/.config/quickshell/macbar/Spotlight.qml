import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Spotlight, macOS Tahoe style: a search capsule with four round section buttons beside it.
// Typing or choosing a section merges the buttons into the capsule and opens the results below.
// Sections: apps, files, actions (menu items and switches), clip; "emoji" comes from the Edit menu.
// A row can be dragged into any window: files, apps (onto the Dock), clipboard entries, emoji, results.
// Nothing runs while it is closed.
Scope {
    id: sp
    property var bar
    property var s
    property var screen
    readonly property bool open: s.spotOpen && screen === s.screenNow
    readonly property string mode: s.spotMode
    readonly property string q: input.text.trim()
    readonly property bool expanded: mode !== "" || q !== ""
    readonly property var tabs: [{ m: "apps", g: "", t: "Applications" }, { m: "files", g: "\u{F0256}", t: "Files" },
                                 { m: "actions", g: "\u{F09FE}", t: "Actions" }, { m: "clip", g: "\u{F018F}", t: "Clipboard" }]
    property int hi: 0
    property var files: []
    property var clips: []
    property var emoji: []
    property var bins: []               // names of all commands
    property var hosts: []              // ssh hosts already known
    property string calc: ""
    property var use: ({})              // how often each app was started
    readonly property int rowH: 44

    // ---------- dragging a row out ----------
    // While something is dragged, Spotlight is invisible and lets the pointer through, but stays open:
    // the drag belongs to its window. `take` = what is being picked up, until its content is ready.
    property bool dragging: false
    property var take: null
    function url(f) { return "file://" + f.split("/").map(encodeURIComponent).join("/") }
    function pick(r) {   // button pressed on a row: clipboard entries are only previews, so fetch the whole content now
        const g = r.drag; take = null; clipD.running = false;
        if (!g) return;
        take = { r: r, mime: null, moved: false }; chip.r = r;   // its icon loads until the drag starts
        if (g.file) take.mime = { "text/uri-list": url(g.file) + "\r\n", "text/plain": g.file, "application/x-macbar-file": g.file };   // the last one for the Dock: Qt programs ask the masked document portal for files and get none
        else if (g.app) take.mime = { "application/x-macbar-app": g.app };
        else if (g.link) take.mime = { "text/uri-list": g.link + "\r\n", "text/plain": g.link };
        else if (g.text) take.mime = { "text/plain": g.text };
        else if (g.clip) {
            const img = g.img ? (g.img.match(/\b(png|jpe?g|gif|webp|bmp|tiff)\b/) || ["png"])[0] : "";
            clipD.img = img !== "";
            clipD.command = img ? ["sh", "-c", 'd="$XDG_RUNTIME_DIR/spotlight"; mkdir -p "$d" && printf "%s" "$1" | cliphist decode > "$d/$2" && printf "%s" "$d/$2"', "clip", g.clip, "Clipboard " + parseInt(g.clip) + "." + img]
                                : ["sh", "-c", 'printf "%s" "$1" | cliphist decode', "clip", g.clip];
            clipD.running = true;
        }
    }
    function lift() {    // the pointer moved far enough, and the content is there
        const t = take;
        if (!t || !t.moved || !t.mime || dragging) return;
        const go = img => {
            if (take !== t) return;      // let go in the meantime
            take = null; dragging = true;
            dragger.Drag.imageSource = img ? img.url : "";
            dragger.Drag.mimeData = t.mime;
            dragger.Drag.active = true;   // starts the drag; copy only: nobody may move or delete the original
        };
        if (!chip.grabToImage(go)) go(null);
    }
    Process { id: clipD; property bool img: false
        stdout: StdioCollector { onStreamFinished: {
            if (!sp.take || !sp.take.r.drag.clip || !text) return;
            sp.take.mime = clipD.img ? { "text/uri-list": sp.url(text) + "\r\n" } : { "text/plain": text };
            sp.lift() } } }

    onOpenChanged: {
        take = null;
        bar.confirm = "";
        if (!open) { input.text = ""; files = []; clips = []; calc = ""; bins = []; emoji = []; return }
        if (bar.active === "cc") s.ccOpen = false; else if (bar.active !== "") bar.closeMenu();
        s.widgetsOpen = s.appsOpen = false; hi = 0;
        Theme.panel = Theme.look((screen.width - 696) / 2, screen.height * 0.2, 696, 90);
        binsP.running = true; bar.refreshLists(); load(); input.forceActiveFocus();
    }
    onModeChanged: { hi = 0; if (open) { load(); input.forceActiveFocus() } }
    onQChanged: { hi = 0; bar.confirm = ""; calc = ""; if (open) later.restart() }
    function load() { if (mode === "clip") clipP.running = true; if (mode === "emoji" && !emoji.length) emojiF.reload(); later.restart() }
    function section(m) { if (m === "apps") { close(); s.appsOpen = true; return } s.spotMode = m; input.text = "" }
    function close() { s.spotOpen = false }

    // ---------- sources ----------
    // Quickshell reports installed apps one by one; take them over once the list is quiet
    property var appList: []
    Connections { target: DesktopEntries.applications; function onValuesChanged() { appsT.restart() } }
    Timer { id: appsT; interval: 200; running: true; onTriggered: sp.appList = DesktopEntries.applications.values.filter(e => !e.noDisplay) }
    Timer { id: later; interval: 160   // after a pause in typing
        onTriggered: {
            if (!sp.open) return;
            findP.running = false; calcP.running = false;
            if ((sp.mode === "" && sp.q.length > 2) || (sp.mode === "files" && sp.q.length > 1)) {
                findP.command = ["fd", "-F", "-i", "--max-results", "300", "--", sp.q, sp.s.home]; findP.running = true;
            } else sp.files = [];
            if (sp.mode === "" && /\d/.test(sp.q) && (/[-+*\/^%()]/.test(sp.q) || / (to|in) /.test(sp.q))) {
                calcP.command = ["timeout", "3", "qalc", "-t", "--", sp.q]; calcP.running = true;
            }
        } }
    Process { id: findP; stdout: StdioCollector { onStreamFinished: {
        if (findP.command[6] !== sp.q) return;   // an older search
        const l = sp.q.toLowerCase();   // best: the name starts with the words, then short paths
        sp.files = text.split("\n").filter(f => f).map(f => { const n = sp.bar.base(f).toLowerCase();
            return { f: f, v: (n.startsWith(l) ? 0 : n.includes(l) ? 100 : 300) + f.split("/").length * 5 + n.length / 10 } })
            .sort((a, b) => a.v - b.v).slice(0, 40).map(x => x.f) } } }
    Process { id: calcP; stdout: StdioCollector { onStreamFinished: if (calcP.command[5] === sp.q) sp.calc = text.trim().split("\n").pop() } }
    Process { id: clipP; command: ["cliphist", "list"]
        stdout: StdioCollector { onStreamFinished: if (sp.open) sp.clips = text.split("\n").filter(l => l) } }
    Process { id: binsP; command: ["sh", "-c", "IFS=:; for d in $PATH; do ls \"$d\" 2>/dev/null; done | sort -u; echo; awk '!/^[|#@]/{split($1,a,\",\"); print a[1]}' ~/.ssh/known_hosts 2>/dev/null | sort -u"]
        stdout: StdioCollector { onStreamFinished: { const p = text.split("\n\n"); sp.bins = p[0].split("\n"); sp.hosts = (p[1] || "").split("\n").filter(h => h) } } }
    FontLoader { id: emojiFont; source: sp.mode === "emoji" ? "file://" + Quickshell.env("HOME") + "/.local/share/fonts/NotoColorEmoji/NotoColorEmoji.ttf" : "" }
    FileView { id: emojiF; path: sp.mode === "emoji" ? Quickshell.shellDir + "/emoji.tsv" : ""
        onLoaded: sp.emoji = text().split("\n").filter(l => l).map(l => l.split("\t")) }
    FileView { id: useF; path: sp.s.stateDir + "apps.json"; printErrors: false
        onLoaded: { try { sp.use = JSON.parse(text()) } catch (e) {} }
        onLoadFailed: rofiF.path = sp.s.home + "/.cache/rofi3.druncache" }
    FileView { id: rofiF; printErrors: false   // first start: take over the counts of the old launcher
        onLoaded: { const u = {}; for (const l of text().split("\n")) { const m = l.match(/^(\d+) (.+)\.desktop$/); if (m) u[m[2]] = +m[1] } sp.use = u } }

    // ---------- results: { t: title, d: detail, icon | g: glyph, run, alt, keep } ----------
    function score(e, l) {
        const n = e.name.toLowerCase();
        if (n.startsWith(l)) return 100;
        if (n.split(/[\s\-_.]+/).some(w => w.startsWith(l))) return 80;
        if (n.includes(l)) return 60;
        if ((e.genericName + " " + e.keywords.join(" ")).toLowerCase().includes(l)) return 40;
        return e.execString.split(" ")[0].toLowerCase().includes(l) ? 30 : 0;
    }
    function apps(l) {
        const a = [];
        for (const e of appList) {
            const v = l ? score(e, l) : 1;
            if (v) a.push({ e: e, v: v + 4 * Math.log2(1 + (use[e.id] || 0)) });
        }
        return a.sort((x, y) => y.v - x.v || x.e.name.localeCompare(y.e.name)).map(x => ({ t: x.e.name, d: x.e.genericName || "Application",
            icon: Quickshell.iconPath(x.e.icon, "application-x-executable"), run: () => start(x.e), drag: { app: x.e.id } }));
    }
    function start(e) {
        const u = Object.assign({}, use); u[e.id] = (u[e.id] || 0) + 1; use = u; useF.setText(JSON.stringify(u));
        if (e.runInTerminal) Quickshell.execDetached(["setsid", "-f", "st", "-e"].concat(e.command)); else e.execute();
    }
    function file(f) {
        const dir = f.endsWith("/");
        return { t: bar.base(f), d: f.replace(s.home, "~").replace(/\/[^\/]*\/?$/, ""), g: dir ? "\u{F0256}" : "\u{F0224}",
                 drag: { file: f }, run: () => Quickshell.execDetached(["xdg-open", f]),
                 alt: () => Quickshell.execDetached(["xdg-open", f.replace(/\/[^\/]*\/?$/, "") || "/"]) };
    }
    function sw(name, on, fn) { return { t: "Turn " + name + (on ? " Off" : " On"), d: "Control", g: "\u{F0521}", run: fn } }
    function actions(l) {
        const S = s, a = [ sw("Wi‑Fi", S.wifiOn, () => S.setWifi(!S.wifiOn)), sw("Bluetooth", S.btOn, () => S.setBt(!S.btOn)),
            sw("Airplane Mode", S.airplane, () => S.setAirplane(!S.airplane)), sw("Focus (Do Not Disturb)", S.focusOn, () => S.setFocus(!S.focusOn)),
            sw("Low Power Mode", bar.pw.saver, () => bar.setSaver(!bar.pw.saver)), sw("Sound", !S.volMuted, () => { if (S.sink) S.sink.muted = !S.sink.muted }),
            { t: "Control Center", d: "Control", g: "\u{F0521}", run: () => bar.openMenuAt("cc") } ];
        for (const h of bar.allItems()) if (h.path !== "File ▸ Open Recent") a.push({ t: h.d.text, d: h.path, g: h.d.glyph || "\u{F09FE}", keep: !!h.d.keep, run: h.d.action });
        // "wifi" also finds "Wi‑Fi"
        const c = x => x.toLowerCase().replace(/[‑\-\s…]/g, "");
        return l ? a.filter(x => c(x.t).includes(c(l))) : a;
    }
    function shell(cmd) { return { t: cmd, d: "Run in Terminal", g: "\u{F018D}", drag: { text: cmd },
        run: () => Quickshell.execDetached(["setsid", "-f", "st", "-e", "sh", "-c", cmd + "; echo; exec \"${SHELL:-sh}\""]),
        alt: () => Quickshell.execDetached(["sh", "-c", cmd]) } }
    function copy(txt) { Quickshell.execDetached(["wl-copy", "--", txt]) }
    // into the text field in use, in any program: Shift+Insert pastes the primary selection in terminals and the clipboard elsewhere
    // (paste-key, not wtype: X11 programs read wtype's Insert as Escape)
    function paste(txt) { Quickshell.execDetached(["sh", "-c", 'wl-copy -- "$1"; wl-copy -p -- "$1"; sleep 0.1; exec "$HOME/.local/bin/paste-key"', "paste", txt]) }
    function web(w) { return { t: "Search the Web for “" + w + "”", d: "DuckDuckGo", g: "\u{F059F}", drag: { link: "https://duckduckgo.com/?q=" + encodeURIComponent(w) },
        run: () => Quickshell.execDetached(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(w)]) } }
    readonly property var results: {
        if (!open || !expanded) return [];
        const l = q.toLowerCase();
        if (mode === "actions") return actions(l);
        if (mode === "files") return (q.length > 1 ? files : bar.recent).map(file);
        if (mode === "clip") return clips.filter(c => c.toLowerCase().includes(l)).slice(0, 200).map(c => {
            const x = c.slice(c.indexOf("\t") + 1), img = x.match(/^\[\[ binary data (.*) \]\]$/);
            return { t: img ? "Image" : x.trim(), d: img ? img[1] : "", g: img ? "\u{F02E9}" : "\u{F018F}", drag: { clip: c, img: img ? img[1] : "" },
                     run: () => Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "clip", c]) } });
        if (mode === "emoji") return emoji.filter(e => l.split(" ").every(w => e[1].includes(w))).slice(0, 200)
            .map(e => ({ t: e[1], d: "Paste", big: e[0], drag: { text: e[0] }, run: () => paste(e[0]), alt: () => copy(e[0]) }));
        if (q.startsWith("?")) return q.length > 1 ? [web(q.slice(1).trim())] : [];
        const r = [];
        const sum = calc;   // calc is cleared before the action runs
        if (sum) r.push({ t: sum, d: "Copy result", g: "\u{F00EC}", drag: { text: sum }, run: () => copy(sum) });
        r.push(...apps(l).slice(0, 5));
        if (l.length > 1) r.push(...actions(l).slice(0, 4));
        r.push(...files.slice(0, 6).map(file));
        if (l.startsWith("ssh")) r.push(...hosts.filter(h => h.includes(l.slice(3).trim())).slice(0, 5).map(h => shell("ssh " + h)));
        const first = q.split(/\s+/)[0];
        if (bins.includes(first)) r.push(shell(q));
        else if (l.length > 1 && !q.includes(" ")) r.push(...bins.filter(b => b.startsWith(q)).slice(0, 2).map(shell));
        r.push(web(q));
        return r;
    }
    // the rows on screen: they stand still while one is held, or a new status value would rebuild them and end the press
    property var shown: []
    function settle() { if (!take) shown = results }
    onTakeChanged: if (!take) Qt.callLater(settle)
    onResultsChanged: { settle(); if (hi >= results.length) hi = Math.max(0, results.length - 1) }
    function step(d) { if (results.length) hi = (hi + d + results.length) % results.length }
    // act once the keyboard is back with the focused window: some actions send keys to it
    function fire(i, other) {
        const r = shown[i]; if (!r) return;
        const f = other && r.alt ? r.alt : r.run;
        if (r.keep) { f(); return }     // "Restart…" asks for a second Return
        close(); act.fn = f; act.restart();
    }
    Timer { id: act; interval: 120; property var fn: null; onTriggered: { const f = fn; fn = null; if (f) f() } }
    function cycle(d) { const l = ["", "apps", "files", "actions", "clip"]; section(l[(Math.max(0, l.indexOf(mode)) + d + l.length) % l.length]) }

    AppsGrid { sp: sp }

    // ---------- windows ----------
    PanelWindow {   // a click anywhere else closes it
        screen: sp.screen; visible: sp.open && !sp.dragging
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: sp.bar.height
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: sp.close() }
    }
    PanelWindow {
        screen: sp.screen; visible: sp.open
        anchors.top: true
        margins.top: Math.round(sp.screen.height * 0.2)
        exclusionMode: ExclusionMode.Ignore; color: "transparent"
        implicitWidth: 696; implicitHeight: sp.expanded ? 60 + 8 * sp.rowH + 28 : 76
        WlrLayershell.namespace: "rofi"            // dwl's live glass
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible && !sp.dragging ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        mask: sp.dragging ? nowhere : null
        Region { id: nowhere }
        MouseArea { anchors.fill: parent; onPressed: sp.close() }   // the clear space around the glass
        Item {   // not a row: those come and go with the results
            id: dragger
            Drag.dragType: Drag.Automatic; Drag.supportedActions: Qt.CopyAction; Drag.proposedAction: Qt.CopyAction
            Drag.hotSpot: Qt.point(24, 18)
            Drag.onDragFinished: { sp.dragging = false; sp.close() }
        }
        Rectangle {   // the picture under the pointer; kept outside the window, hidden it would lose its icon
            id: chip
            property var r: ({})
            y: -100; height: 36; width: 52 + chipT.width; radius: 12; color: Theme.deep
            Image { x: 10; width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter; visible: !!chip.r.icon; sourceSize: Qt.size(56, 56); source: chip.r.icon ?? "" }
            Text { x: 10; width: 24; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter; color: "white"
                text: chip.r.big ?? chip.r.g ?? ""; font.family: chip.r.big ? emojiFont.name || "Noto Color Emoji" : Theme.sym; font.pixelSize: 19 }
            Text { id: chipT; x: 42; width: Math.min(implicitWidth, 260); anchors.verticalCenter: parent.verticalCenter; color: "white"
                text: chip.r.t ?? ""; textFormat: Text.PlainText; maximumLineCount: 1; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 14 }
        }

        Item {   // capsule, and the results in the same piece of glass
            id: box; visible: !sp.dragging; x: 8; y: 8; height: 60 + (sp.expanded ? list.height + 10 : 0)
            width: sp.expanded ? 680 : 680 - 4 * 70
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent }
            GlassSlab { anchors.fill: parent; cornerR: 30; look: Theme.panel }
            Text {
                id: lens; x: 20; height: 60; verticalAlignment: Text.AlignVCenter; color: Theme.panel.dim; font.family: Theme.sym; font.pixelSize: 24
                text: sp.mode === "emoji" ? "\u{F01F5}" : sp.tabs.find(t => t.m === sp.mode)?.g || (sp.mode === "apps" ? "\u{F003B}" : "\u{F0349}")
            }
            TextInput {
                id: input; x: 56; width: parent.width - x - 20; height: 60; verticalAlignment: TextInput.AlignVCenter
                color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 22; clip: true; focus: true; selectByMouse: true
                selectionColor: Theme.accent
                Text { height: 60; verticalAlignment: Text.AlignVCenter; visible: !input.text; color: Theme.panel.dim; font: input.font
                    text: sp.mode === "" ? "Spotlight Search" : sp.mode === "emoji" ? "Emoji & Symbols" : sp.tabs.find(t => t.m === sp.mode).t }
                Keys.onPressed: e => {
                    const c = e.modifiers & Qt.ControlModifier;
                    if (e.key === Qt.Key_Escape) { if (input.text) input.text = ""; else if (sp.mode) sp.section(""); else sp.close() }
                    else if (e.key === Qt.Key_Down || (c && (e.key === Qt.Key_J || e.key === Qt.Key_N))) sp.step(1);
                    else if (e.key === Qt.Key_Up || (c && (e.key === Qt.Key_K || e.key === Qt.Key_P))) sp.step(-1);
                    else if (c && (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab)) sp.cycle(e.key === Qt.Key_Tab ? 1 : -1);
                    else if (e.key === Qt.Key_Tab) sp.step(1);
                    else if (e.key === Qt.Key_Backtab) sp.step(-1);
                    else if (c && e.key >= Qt.Key_1 && e.key <= Qt.Key_4) sp.section(sp.tabs[e.key - Qt.Key_1].m);
                    else if (e.key === Qt.Key_Backspace && !input.text && sp.mode) sp.section("");
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) sp.fire(sp.hi, c);
                    else return;
                    e.accepted = true;
                }
            }
            Rectangle { visible: sp.expanded && list.count > 0; x: 16; y: 60; width: parent.width - 32; height: 1; color: Theme.panel.line }
            Text { visible: sp.expanded && !list.count; x: 24; y: 60; height: sp.rowH; verticalAlignment: Text.AlignVCenter; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 14
                text: sp.mode === "files" && sp.q.length < 2 ? "Type to search your home folder" : "No Results" }
            ListView {
                id: list; x: 10; y: 65; width: parent.width - 20; clip: true
                height: Math.max(1, Math.min(8, count)) * sp.rowH
                visible: sp.expanded; model: sp.shown; currentIndex: sp.hi
                boundsBehavior: Flickable.StopAtBounds; highlightMoveDuration: 0
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property var modelData
                    readonly property bool lit: index === sp.hi
                    width: ListView.view.width; height: sp.rowH; radius: 14
                    color: lit ? Theme.deep : "transparent"
                    Image { x: 12; width: 28; height: 28; anchors.verticalCenter: parent.verticalCenter; visible: !!row.modelData.icon
                        sourceSize: Qt.size(56, 56); asynchronous: true; source: row.modelData.icon ?? "" }
                    Text { x: 12; width: 28; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.big ?? row.modelData.g ?? ""; color: row.lit ? "white" : Theme.panel.ink; font.family: row.modelData.big ? emojiFont.name || "Noto Color Emoji" : Theme.sym; font.pixelSize: 21 }
                    Text { anchors { left: parent.left; leftMargin: 52; right: sub.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        text: row.modelData.t; textFormat: Text.PlainText; maximumLineCount: 1; elide: Text.ElideRight; color: row.lit ? "white" : Theme.panel.ink; font.family: Theme.font; font.pixelSize: 15 }
                    Text { id: sub; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, 280); textFormat: Text.PlainText; elide: Text.ElideMiddle
                        text: row.modelData.d; color: row.lit ? "white" : Theme.panel.dim; font.family: Theme.font; font.pixelSize: 12 }
                    MouseArea { anchors.fill: parent; hoverEnabled: true
                        preventStealing: true; property real px; property real py
                        onPressed: m => { px = m.x; py = m.y; sp.pick(row.modelData) }
                        onReleased: sp.take = null
                        onCanceled: sp.take = null
                        onPositionChanged: m => {
                            if (!pressed) { sp.hi = row.index; return }   // not onEntered: rows moving under a resting pointer must not select
                            if (sp.take && !sp.take.moved && Math.hypot(m.x - px, m.y - py) > 8) { sp.take.moved = true; sp.lift() }
                        }
                        onClicked: m => { if (!sp.dragging && Math.hypot(m.x - px, m.y - py) <= 8) sp.fire(row.index, m.modifiers & Qt.ControlModifier) } }
                }
            }
        }
        Repeater {   // the round section buttons
            model: 4
            delegate: Item {
                id: tab
                required property int index
                readonly property var t: sp.tabs[index]
                width: 60; height: 60; y: 8
                x: sp.expanded ? 628 : 8 + 400 + 10 + index * 70
                opacity: sp.expanded ? 0 : 1; scale: sp.expanded ? 0.6 : tm.pressed ? 0.94 : 1
                visible: opacity > 0 && !sp.dragging
                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 130 } }
                Behavior on scale { NumberAnimation { duration: 150 } }
                GlassSlab { anchors.fill: parent; cornerR: 30; look: Theme.panel }
                Rectangle { anchors.fill: parent; radius: 30; color: Qt.rgba(1, 1, 1, tm.containsMouse ? 0.12 : 0) }
                Text { anchors.centerIn: parent; text: tab.t.g; color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 26 }
                Item {   // the "A" of the App Store, which the icon font does not have
                    visible: tab.t.m === "apps"; anchors.centerIn: parent; width: 26; height: 24
                    Rectangle { x: 8; y: 0; width: 2.6; height: 25; radius: 1.3; color: Theme.panel.ink; rotation: 29; antialiasing: true }
                    Rectangle { x: 15.4; y: 0; width: 2.6; height: 25; radius: 1.3; color: Theme.panel.ink; rotation: -29; antialiasing: true }
                    Rectangle { x: 0; y: 15; width: 26; height: 2.6; radius: 1.3; color: Theme.panel.ink; antialiasing: true }
                }
                MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; onClicked: sp.section(tab.t.m) }
            }
        }
    }
}
