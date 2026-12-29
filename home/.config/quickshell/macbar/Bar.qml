import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import "appmenus.js" as AppMenus

// macOS menu bar for dwl. Left: system menu, app menu, Window/View/Go menus, Draw (Inkpane).
// Right: menu extras (each opens a macOS style menu), Control Center, clock.
PanelWindow {
    id: bar
    property var shell
    readonly property var s: shell
    readonly property var dwl: s.dwl_.on(screen?.name ?? "")   // the desktops of this screen
    visible: s.barVisible
    anchors { top: true; left: true; right: true }
    implicitHeight: 28   // MacShell / macOS menu bar height
    exclusiveZone: 28
    color: "transparent"
    WlrLayershell.namespace: "waybar"   // in dwl's glasslayers: blurred wallpaper behind
    WlrLayershell.layer: WlrLayer.Top

    // ---------- helpers ----------
    readonly property string mb: Quickshell.env("HOME") + "/.local/bin/"
    function key(mods, k) {   // press a dwl key binding (MODKEY is Alt)
        const a = ["wtype"];
        for (const m of mods) a.push("-M", m);
        a.push("-k", k);   // a key name; without -k "space" is typed as s, p, a, c, e
        for (const m of mods) a.push("-m", m);
        Quickshell.execDetached(a);
    }
    function term(title, cmd) { s.run("setsid -f " + s.toolTerm + "-T '" + title + "' -e bash -c \"" + cmd + "; echo; read -rsn1 -p 'press any key to close'\"") }
    function appName(a) {
        const names = { "st-256color": "Terminal", "st": "Terminal", "spterm": "Terminal", "barpopterm": "Terminal", "spfm": "Files", "org.pwmt.zathura": "Zathura", "foot": "Terminal", "org.gnome.Nautilus": "Files", "code-oss": "Code" };
        if (!a) return "Finder";
        if (names[a]) return names[a];
        const e = DesktopEntries.heuristicLookup(a);   // the name the app gives itself
        if (e && e.name && e.name.length < 26) return e.name.replace(/ \(Launcher\)$/, "");
        const n = a.split(".").pop().replace(/-256color$/, "");
        return n.charAt(0).toUpperCase() + n.slice(1);
    }
    function showTip(item, text) { tip.show(item, text) }
    function hideTip() { tip.hide() }

    // ---------- derived state ----------
    readonly property int batPct: {
        const n = (s.bat_.text.match(/\d+(?=%)/g) || []).map(Number);
        return n.length ? Math.round(n.reduce((a, b) => a + b, 0) / n.length) : 0;
    }
    readonly property bool charging: s.bat_.cls === "charging" || /Charging|AC/.test(s.bat_.tip) && !/Discharging/.test(s.bat_.tip)
    readonly property bool filling: s.bat_.cls === "charging"   // really charging; `charging` above = plugged in
    readonly property int wifiBars: {
        if (s.wifi_.cls !== "connected") return -1;
        const m = s.wifi_.tip.match(/(-\d+) dBm/); const d = m ? +m[1] : -60;
        return d > -55 ? 4 : d > -65 ? 3 : d > -75 ? 2 : 1;
    }
    readonly property string wifiGlyph: ["\u{F092E}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"][wifiBars < 0 ? 0 : wifiBars]
    readonly property string volGlyph: s.volMuted ? "\u{F075F}" : s.volPct < 34 ? "\u{F057F}" : s.volPct < 67 ? "\u{F0580}" : "\u{F057E}"
    readonly property bool micMuted: Pipewire.defaultAudioSource?.audio?.muted ?? false
    readonly property bool micOn: /^w\d+$/.test(s.mic_.cls)
    readonly property bool recOn: s.rec_.cls !== "" && !/idle|off/.test(s.rec_.cls) && s.rec_.text.trim() !== ""
    readonly property bool sharing: /recording/.test(s.rec_.cls)    // purple tile
    readonly property bool camOn: /camera/.test(s.rec_.cls)         // green dot beside Control Center
    readonly property bool browser: /floorp|firefox/i.test(dwl.appid)   // History, Bookmarks, Profiles and Tab menus
    // menus of the app in front (appmenus.js)
    readonly property var menusOf: AppMenus.find(dwl.appid)
    readonly property var extraTitles: Object.keys(menusOf.titles || {})
    onMenusOfChanged: Qt.callLater(() => {   // the app went away while one of its menus was open
        const a = active;
        if (a.startsWith("x:") && !extraTitles.includes(a.slice(2)) || a === "format" && !formats || ["history", "bookmarks", "profiles", "tab"].includes(a) && !browser) closeMenu() })
    readonly property bool formats: menusOf.format === true || browser && /Google Docs|Google Slides|Notion|Gmail|Outlook|Word/.test(dwl.title)
    function rowsOf(list) { return (list || []).map(r => { if (r === "-") return { sep: true }; const k = AppMenus.split(r[1]);
        return { text: r[0], right: AppMenus.label(r[1]), action: () => sendKeys(k.mods, k.k) } }) }
    function withApp(name, rows) { const a = rowsOf(menusOf[name]); return a.length ? a.concat([{ sep: true }], rows) : rows }
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null
    readonly property int windowsHere: dwl.tags[curTag]?.c ?? 0
    readonly property string kbText: (s.kb_.text() || "us").trim()
    readonly property int curTag: { for (let i = 0; i < dwl.tags.length; i++) if (dwl.tags[i].s === 1) return i; return 0 }

    // windows of the app in front, and all others (the Dock knows which window belongs to which app)
    readonly property var appWins: dwl.appid === "" ? [] : s.dock_.wins[s.dock_.keyOf(dwl.appid)] ?? []
    readonly property var allWins: ToplevelManager.toplevels.values.filter(t => t.appId && t.appId !== "barpop")
    readonly property var pads: ["spterm", "spfm", "org.keepassxc.KeePassXC"]   // put-away scratchpads are not "hidden windows"
    readonly property var hiddenWins: allWins.filter(t => t.minimized && !pads.includes(t.appId))
    readonly property var otherWins: allWins.filter(t => !t.minimized && t.screens.length > 0 && !appWins.includes(t))
    function hide(list) { for (const t of list) if (!t.minimized) t.minimized = true }
    function winRow(t) { return { text: short(t.title || appName(t.appId)), check: t.activated, right: t.minimized ? "◆" : "", action: () => t.activate(), ctx: () => winCtx(t) } }

    // ---------- menus ----------
    property string active: ""
    property string confirm: ""          // Force Quit waits for a second click
    onActiveChanged: s.menuOpen = active !== "" && active !== "cc"
    property var btData: ({ on: s.bt_.cls !== "off", devices: [] })
    property var recent: []              // recently used files (~/.local/share/recently-used.xbel)
    property var procs: []               // for Force Quit
    property int updates: -1             // pending package updates, -1 = not checked
    property double updAt: 0
    Process { id: recentProc
        command: ["sh", "-c", "grep -o 'href=\"file://[^\"]*\"' \"$HOME/.local/share/recently-used.xbel\" 2>/dev/null | sed 's/^href=\"file:\\/\\///; s/\"$//' | tac | awk '!seen[$0]++' | head -12"]
        stdout: StdioCollector { onStreamFinished: bar.recent = text.split("\n").filter(l => l).map(l => { try { return decodeURIComponent(l) } catch (e) { return l } }) } }
    property var hungry: null            // battery menu: apps that use much energy now, null = still measuring
    Process { id: hungryProc; command: [bar.s.st + "energy_apps"]
        stdout: StdioCollector { onStreamFinished: bar.hungry = text.split("\n").filter(l => l).map(l => { const i = l.indexOf(" "); return { pct: +l.slice(0, i), name: l.slice(i + 1) } }) } }
    Process { id: procsProc
        command: ["sh", "-c", "ps -u \"$USER\" -o pid=,rss=,comm= --sort=-rss | awk '$2 > 20000 && $3 !~ /^(dwl|Xwayland|qs|quickshell|pipewire|wireplumber|pipewire-pulse|systemd|dbus-.*|sh|bash|zsh)$/' | head -10"]
        stdout: StdioCollector { onStreamFinished: bar.procs = text.split("\n").filter(l => l.trim()).map(l => { const f = l.trim().split(/\s+/); return { pid: f[0], mb: Math.round(f[1] / 1024), name: f.slice(2).join(" ") } }) } }
    Process { id: updProc
        command: ["sh", "-c", "checkupdates 2>/dev/null | wc -l"]
        stdout: StdioCollector { onStreamFinished: { bar.updates = parseInt(text) || 0; bar.updAt = Date.now() } } }
    // Floorp's own database, only read, and only when one of the two menus opens
    property var visited: []
    property var marks: []
    readonly property string placesCmd: "p=$(sed -n '/^\\[Profile/,/^$/s/^Path=//p' \"$HOME/.floorp/profiles.ini\" | head -1); exec sqlite3 -json \"file:$HOME/.floorp/$p/places.sqlite?immutable=1\" "
    function parsed(t) { try { return JSON.parse(t) } catch (e) { return [] } }
    Process { id: visitedProc
        command: ["sh", "-c", bar.placesCmd + "\"select title, url, max(last_visit_date) d from moz_places where hidden = 0 and title <> '' and last_visit_date is not null group by title order by d desc limit 12\""]
        stdout: StdioCollector { onStreamFinished: bar.visited = bar.parsed(text) } }
    Process { id: marksProc
        command: ["sh", "-c", bar.placesCmd + "\"select f.title folder, b.title, p.url from moz_bookmarks b join moz_places p on p.id = b.fk join moz_bookmarks f on f.id = b.parent where b.type = 1 and p.url not like 'place:%' order by f.id, b.position\""]
        stdout: StdioCollector { onStreamFinished: bar.marks = bar.parsed(text) } }
    property var profiles: []
    FileView { id: profF; path: Quickshell.env("HOME") + "/.floorp/profiles.ini"; printErrors: false
        onLoaded: bar.profiles = (text().match(/^Name=.*$/gm) || []).map(l => l.slice(5)) }
    function openUrl(u) { Quickshell.execDetached(["floorp", u]) }
    function plain(t) { return (t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;") }
    function short(t) { t = t.replace(/[<\n]/g, " "); return t.length > 48 ? t.slice(0, 47) + "…" : t }
    function base(f) { return f.replace(/\/+$/, "").split("/").pop() }
    function openFile(f) { s.run("xdg-open '" + f.replace(/'/g, "'\\''") + "' >/dev/null 2>&1 &") }
    readonly property bool inSt: /^st(-256color)?$/.test(dwl.appid)
    // keys for the focused window, sent once the menu has given the keyboard back
    function sendKeys(mods, k) { Qt.callLater(() => keyT.go(mods, k)) }
    Timer { id: keyT; interval: 180; property var mods: []; property string k: ""
        function go(m, kk) { mods = m; k = kk; restart() }
        onTriggered: bar.key(mods, k) }
    function recentItems() {
        if (!recent.length) return [{ text: "No Recent Items", disabled: true }];
        const a = [{ header: "Documents" }];
        for (const f of recent) a.push({ text: base(f), action: () => openFile(f), ctx: () => fileCtx(f) });
        a.push({ sep: true }, { text: "Clear Menu", action: () => { s.run("rm -f \"$HOME/.local/share/recently-used.xbel\""); recent = [] } });
        return a;
    }
    // every item of the menu bar, for the Help search
    function allItems() {
        const out = [], seen = {};
        const titles = { system: "System", app: appName(dwl.appid), file: "File", edit: "Edit", view: "View", go: "Go", window: "Window" };
        if (formats) titles.format = "Format";
        for (const x of extraTitles) titles["x:" + x] = x;
        if (browser) Object.assign(titles, { history: "History", bookmarks: "Bookmarks", profiles: "Profiles", tab: "Tab" });
        const walk = (list, path) => { for (const d of list) {
            if (d.sub) walk(d.sub, path + " ▸ " + d.text);
            else if (d.text && d.action && !d.disabled && !seen[path + d.text]) { seen[path + d.text] = 1; out.push({ d: d, path: path }) } } };
        for (const n in titles) walk(items(n), titles[n]);
        return out;
    }
    function openMenu(name, item) { openMenuAt(name, item.mapToItem(null, 0, 0).x) }
    function openMenuAt(name, x) {
        hideTip(); s.spotOpen = false; s.here(screen);
        if (name === "cc") { s.widgetsOpen = false; switching = true; pop.visible = false; switching = false; active = "cc"; s.ccOpen = true; return }
        if (s.ccOpen) { ccSwitch = true; s.ccOpen = false; ccSwitch = false }
        confirm = "";
        // two menu windows take turns: the old one fades out where it is while the new one drops down
        const old = pop.visible ? pop : null;
        if (old) pop = old === menuA ? menuB : menuA;
        pop.name = name; active = name;
        bar.pop.search = name === "help";
        bar.pop.menuWidth = name === "help" || name === "temp" ? 300 : ["power", "wifi", "battery", "rec", "sound"].includes(name) ? 290 : 240;
        bar.pop.wantX = x - 4;
        if (name === "wifi") { s.wifiNet_.refresh(); s.wifiNet_.scan() }
        if (name === "bt") btProc.running = true;
        if (name === "history") visitedProc.running = true;
        if (name === "bookmarks") marksProc.running = true;
        if (name === "profiles") profF.reload();
        if (["power", "battery", "system"].includes(name)) pwProc.running = true;
        if (name === "battery") { hungry = null; hungryProc.running = true; healthProc.running = true }
        if (name === "cpu") { busy = null; busyProc.running = true }
        if (name === "ram") procsProc.running = true;
        if (name === "display") s.light_.refresh();
        if (name === "system" || name === "file") recentProc.running = true;
        if (name === "system") { procsProc.running = true; if (Date.now() - updAt > 30 * 60000 && !updProc.running) updProc.running = true }
        if (s.widgetsOpen) s.widgetsOpen = false;
        if (old) old.visible = false;
        pop.open();
    }
    function findItem(name) {
        const f = r => { for (const c of r.children) { if (c.menu === name) return c; const x = f(c); if (x) return x } return null };
        return f(left) || f(right);
    }
    property bool ccSwitch: false
    function closeMenu() { bar.pop.visible = false }
    function refreshLists() { recentProc.running = true; procsProc.running = true; pwProc.running = true }   // for Spotlight
    Connections { target: s; function onCcOpenChanged() { if (!s.ccOpen && !bar.ccSwitch && bar.active === "cc") bar.active = "" } }
    readonly property var order: { const o = ["system", "app", "file", "edit", "format", "view", "history", "bookmarks", "profiles", "tab"].concat(extraTitles.map(x => "x:" + x),
        ["go", "window", "help", "inkpane", "cpu", "temp", "ram", "gpu", "rec", "mic", "focus", "play", "sound", "bt", "battery", "wifi", "kb", "cc"]); return o }
    function stepMenu(dir) {   // Left/Right arrows walk the menu titles, like macOS
        let i = order.indexOf(active);
        for (let k = 0; k < order.length; k++) {
            i = (i + dir + order.length) % order.length;
            const it = findItem(order[i]);
            if (it && it.visible) { openMenu(order[i], it); return }
        }
    }
    function toggleMenu(name, item) { if (active === name) { if (name === "cc") s.ccOpen = false; else bar.pop.visible = false } else openMenu(name, item) }
    function ask(what) { return { text: what + "…", action: () => s.askPower(what) } }   // PowerDialog.qml asks again

    function items(name) {
        if (name.startsWith("x:")) return rowsOf((menusOf.titles || {})[name.slice(2)]);
        const rows = fixedItems(name);
        if (name === "go" && menusOf.folders) return folderRows().concat([{ sep: true }], rows);
        return ["file", "edit", "view", "go"].includes(name) ? withApp(name, rows) : rows;
    }
    // ---- right click menus of the rows (`ctx` in MacMenu.qml) ----
    function copy(t) { Quickshell.execDetached(["wl-copy", "--", String(t)]) }
    function exec(...a) { Quickshell.execDetached(a) }
    function copyRow(what, t) { return { text: "Copy " + what, disabled: !t, action: () => copy(t) } }
    function winCtx(t) {
        const k = s.dock_.keyOf(t.appId), all = (s.dock_.wins[k] ?? []).slice(), n = appName(t.appId);
        return [
            { text: "Bring to Front", bold: true, action: () => t.activate() },
            { text: t.minimized ? "Show" : "Hide", action: () => t.minimized = !t.minimized },
            { text: t.fullscreen ? "Exit Full Screen" : "Enter Full Screen", action: () => { const on = !t.fullscreen; t.activate(); t.fullscreen = on } },
            { sep: true },
            { text: "New Window of " + n, action: () => s.dock_.newWindow(k) },
            copyRow("Window Title", t.title),
            { sep: true },
            { text: "Close Window", danger: true, action: () => t.close() },
            ...(all.length > 1 ? [{ text: "Quit " + n + " (" + all.length + " Windows)", danger: true, action: () => { for (const w of all) if (w) w.close() } }] : []) ];
    }
    function linkCtx(url, title) { return [
        { text: "Open in New Tab", bold: true, action: () => openUrl(url) },
        { text: "Open in New Window", action: () => exec("floorp", "--new-window", url) },
        { text: "Open in Private Window", action: () => exec("floorp", "--private-window", url) },
        { sep: true }, copyRow("Link", url), copyRow("Title", title) ] }
    function fileCtx(f) { return [
        { text: "Open", bold: true, action: () => openFile(f) },
        { text: "Show in Finder", action: () => exec("nautilus", "--select", f) },
        { text: "Open Terminal Here", action: () => exec("sh", "-c", 'cd -- "$(dirname -- "$1")" && exec setsid -f st', "sh", f) },
        { sep: true }, copyRow("Name", base(f)), copyRow("Path", f),
        { sep: true }, { text: "Move to Trash", danger: true, action: () => exec("gio", "trash", "--", f) } ] }
    function folderCtx(p) { const dir = p.startsWith("/"), a = [{ text: "Open", bold: true, action: () => exec("nautilus", "--new-window", p) }];
        if (dir) a.push({ text: "Open in Terminal", action: () => exec("sh", "-c", 'cd -- "$1" && exec setsid -f st', "sh", p) }, { sep: true }, copyRow("Path", p));
        return a }
    function procCtx(p) { return [
        { info: "Process " + p.pid + (p.mb ? "  ·  " + p.mb + " MB" : "") },
        { text: "Quit", action: () => exec("kill", p.pid) },
        { text: "Force Quit", danger: true, action: () => exec("kill", "-9", p.pid) },
        { sep: true }, copyRow("Process ID", p.pid), { text: "Open Activity Monitor", action: () => s.run(s.toolTerm + "-e btop") } ] }
    function wifiCtx(n) {
        const N = s.wifiNet_, a = [{ info: (n.sec === "open" ? "No password" : n.sec === "8021x" ? "Company network" : "Secured") + "  ·  " + (["", "Weak", "Fair", "Good", "Strong"][Math.min(4, n.bars)] || "Weak") + " signal" }, { sep: true }];
        if (n.on) a.push({ text: "Disconnect", bold: true, action: () => N.disconnect() }, { text: "Reconnect", action: () => N.rejoin(n) });
        else a.push({ text: n.known || n.sec === "open" ? "Connect" : "Connect…", bold: true, action: () => N.join(n) });
        if (n.known) a.push({ sep: true }, { text: "Join Automatically", check: n.auto, action: () => N.autoJoin(n, !n.auto) });
        a.push({ sep: true }, copyRow("Network Name", n.ssid));
        if (n.on) a.push(copyRow("IP Address", (s.wifi_.tip.match(/IP: ([\d.]+)/) || [])[1]),
            { text: "Open Router Page", action: () => s.run("g=$(ip -4 route show default dev wlan0 | awk '{print $3; exit}'); [ -n \"$g\" ] && exec floorp \"http://$g/\"") });
        if (n.known) a.push({ sep: true }, { text: "Forget This Network", danger: true, action: () => N.forget(n) });
        return a;
    }
    function btRun(cmd, d, extra) { Quickshell.execDetached([mb + "bt-connect.sh", cmd, d.mac, d.name].concat(extra ? [extra] : [])); btLater.n = 0; btLater.restart() }
    function btCtx(d) {
        const a = [];
        if (d.battery) a.push({ info: "Battery " + d.battery + "%" }, { sep: true });
        if (!d.paired) return a.concat([
            { text: "Pair and Connect", bold: true, action: () => btRun("connect", d) },
            { text: "Pair Only", action: () => btRun("pair", d) },
            { sep: true }, copyRow("Name", d.name), copyRow("Address", d.mac) ]);
        a.push(d.connected ? { text: "Disconnect", bold: true, action: () => btRun("disconnect", d) } : { text: "Connect", bold: true, action: () => btRun("connect", d) },
            { sep: true },
            { text: "Connect Automatically", check: !!d.trusted, action: () => btRun(d.trusted ? "untrust" : "trust", d) },
            { text: "Rename…", action: () => s.auth_.ask({ icon: "\u{F00AF}", title: "Rename “" + d.name + "”", text: "This name is shown on this computer only.", ok: "Rename", doing: "Renaming",
                fields: [{ name: "New Name", min: 1 }], accept: v => { s.auth_.done(); btRun("rename", d, v[0]) } }) },
            { sep: true }, copyRow("Name", d.name), copyRow("Address", d.mac),
            { sep: true }, { text: "Unpair and Forget", danger: true, action: () => btRun("forget", d) });
        return a;
    }
    // a speaker or a microphone; kind: "sink" or "source"
    function levels(set) { return [100, 75, 50, 25].map(v => ({ text: v + "%", action: () => set(v) })) }
    function deviceCtx(n, kind) {
        const cur = kind === "sink" ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource, on = !!cur && cur.id === n.id;
        return [
            { text: kind === "sink" ? "Use for Sound Output" : "Use as Microphone", bold: true, check: on, action: () => { if (kind === "sink") Pipewire.preferredDefaultAudioSink = n; else Pipewire.preferredDefaultAudioSource = n } },
            { sep: true },
            { text: "Mute or Unmute", action: () => exec("pactl", "set-" + kind + "-mute", n.name, "toggle") },
            { text: "Volume", sub: levels(v => exec("pactl", "set-" + kind + "-volume", n.name, v + "%")) },
            { sep: true }, copyRow("Name", n.description || n.name), { text: "Sound Settings…", action: () => s.run("pavucontrol -t " + (kind === "sink" ? 3 : 4)) } ];
    }
    function streamCtx(g, off, win) {
        const mine = g.nodes.map(n => n.id), live = () => streams.filter(n => mine.includes(n.id)), def = Pipewire.defaultAudioSink;
        const sinks = Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n.audio);
        const a = win ? [{ text: "Show Window", bold: true, action: () => win.activate() }, { sep: true }] : [];
        a.push({ text: off ? "Unmute" : "Mute", action: () => { for (const n of live()) n.audio.muted = !off } },
            { text: "Mute All Others", disabled: streams.length === g.nodes.length, action: () => { for (const n of streams) if (n.audio) n.audio.muted = !mine.includes(n.id) } },
            { text: "Volume", sub: levels(v => { for (const n of live()) { n.audio.muted = false; n.audio.volume = v / 100 } }) },
            { text: "Play Through", disabled: sinks.length < 2, sub: sinks.map(k => ({ text: k.description || k.nickname || k.name, right: def && k.id === def.id ? "Default" : "",
                action: () => { for (const n of live()) exec("pactl", "move-sink-input", n.properties["object.serial"], k.name) } })) });
        return a;
    }
    function shotCtx(cmd) { return [
        { text: "Capture Now", bold: true, action: () => s.run("sleep .4; " + s.sc + cmd) },
        ...[5, 10].map(n => ({ text: "Capture in " + n + " Seconds", action: () => s.run("sleep " + n + "; " + s.sc + cmd) })),
        { sep: true }, { text: "Open Screenshots Folder", action: () => s.run("exec nautilus --new-window \"$HOME/Pictures/Screenshots\"") } ] }
    function chargeLimit(mode) { s.run("if doas /usr/local/bin/charge-mode " + mode + " >/dev/null 2>&1; then notify-send -a Battery 'Battery' 'Charging stops at " + (mode === "full" ? 100 : 80) + "%'; else notify-send -u critical -a Battery 'Battery' 'The charge limit could not be changed'; fi") }
    function batteryCtx(b) { const h = health[b] || {}; return [
        { info: h.pct ? "Health " + h.pct + "%" + (h.cycles > 0 ? "  ·  " + h.cycles + " cycles" : "") : "Health not known" },
        ...(h.stop ? [{ info: "Charging stops at " + h.stop + "%" }] : []),
        { sep: true }, { header: "Charge Limit, both Batteries" },
        { text: "80%  (longer life)", check: h.stop === 80, action: () => chargeLimit("desk") },
        { text: "100%  (longest time away)", check: h.stop === 100, action: () => chargeLimit("full") } ] }
    property var health: ({})            // battery menu: {BAT0: {pct, cycles, stop}}
    Process { id: healthProc
        command: ["sh", "-c", "for d in /sys/class/power_supply/BAT*; do r() { cat \"$d/$1\" 2>/dev/null || echo 0; }; echo \"${d##*/} $(r energy_full) $(r energy_full_design) $(r cycle_count) $(r charge_control_end_threshold)\"; done"]
        stdout: StdioCollector { onStreamFinished: { const h = {}; for (const l of text.trim().split("\n")) { const f = l.split(" "); h[f[0]] = { pct: +f[2] ? Math.min(100, Math.round(f[1] / f[2] * 100)) : 0, cycles: +f[3], stop: +f[4] } } bar.health = h } } }
    property var busy: null              // CPU menu: what works hardest now, null = still measuring
    Process { id: busyProc
        command: ["sh", "-c", "top -b -n 2 -d 0.8 -o %CPU -u \"$(id -u)\" -w 200 | awk '/^top/ { n++ } n == 2 && $1 ~ /^[0-9]+$/ && $9 >= 1 && $12 !~ /^(dwl|Xwayland|qs|quickshell|top|pipewire.*|wireplumber|systemd|dbus-.*)$/ { p = $1; c = $9; $1=$2=$3=$4=$5=$6=$7=$8=$9=$10=$11=\"\"; sub(/^ +/, \"\"); print p, c, $0 }' | head -6"]
        stdout: StdioCollector { onStreamFinished: bar.busy = text.split("\n").filter(l => l).map(l => { const f = l.split(" "); return { pid: f[0], pct: Math.round(+f[1]), name: f.slice(2).join(" ") } }) } }
    function procRows(list, right) { return list === null ? [{ info: "Measuring…" }] : !list.length ? [{ info: "Nothing to show" }]
        : list.map(p => ({ text: p.name, right: right(p), action: () => s.run(s.toolTerm + "-e btop"), ctx: () => procCtx(p) })) }
    // ---- volume of each window that plays sound (Sound menu) ----
    readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio)
    PwObjectTracker { objects: bar.streams }   // names and volumes are only known for tracked nodes
    function windowRows() {
        const K = s.dock_, all = {}, a = [];
        for (const n of streams) {
            const p = n.properties, app = p["application.name"] || n.description || n.name, media = (p["media.name"] || "").trim();
            // the app's windows: compare its names with the app-ids
            const ids = [p["pipewire.access.portal.app_id"], p["application.process.binary"], app, n.name].filter(x => x).map(x => x.toLowerCase());
            const same = t => { const i = t.appId.toLowerCase(); return ids.includes(i) || ids.includes(i.split(".").pop()) };
            const wins = allWins.filter(same);
            // browsers name the stream after the tab; others say "Playback" or their own name
            const generic = !media || media.toLowerCase() === app.toLowerCase() || /^(audio ?stream|playback|audio stream|playstream|audio-src|output|.*audio output)( ?#?\d+)?$/i.test(media);
            const title = generic ? (wins.length === 1 && wins[0].title ? wins[0].title : appName(wins[0]?.appId ?? app)) : media;
            const id = app + "\n" + title;
            if (all[id]) { all[id].nodes.push(n); continue }   // one tab can play through several streams
            all[id] = { title: title, nodes: [n], win: wins.length === 1 ? wins[0] : wins.find(w => w.title.includes(media) && media) ?? null, key: K.keyOf(wins[0]?.appId ?? ids[0]) };
        }
        for (const id in all) {
            const g = all[id], vol = Math.max(...g.nodes.map(n => n.audio.volume)), off = g.nodes.every(n => n.audio.muted);
            a.push({ volume: Math.round(vol * 100), max: 153, muted: off,   // 153 % = +11 dB, as far as pavucontrol goes
                      title: g.title, icon: K.builtin[g.key] || K.entry(g.key) ? K.iconOf(g.key) : "",
                     move: v => { for (const n of g.nodes) { if (!n.audio) continue; n.audio.muted = false; n.audio.volume = Math.round(v) / 100 } },
                     mute: () => { for (const n of g.nodes) if (n.audio) n.audio.muted = !off },
                     ctx: () => streamCtx(g, off, g.win) });
        }
        a.push(systemRow());
        return a;
    }
    // messages and bells have no stream while they are silent: the sound server keeps their volume (helper/system-sounds)
    property int sysVol: 100
    property bool sysMuted: false
    function systemRow() {
        const set = v => { sysVol = Math.round(v); sysMuted = false; sysT.restart() };
        const mute = () => { sysMuted = !sysMuted; exec(s.sc + "system-sounds", sysMuted ? "mute" : "unmute") };
        return { volume: sysVol, max: 153, muted: sysMuted, title: "System Sounds", icon: "", move: set, mute: mute,
                 ctx: () => [{ text: sysMuted ? "Unmute" : "Mute", action: mute }, { text: "Volume", sub: levels(set) }] };
    }
    Timer { id: sysT; interval: 120; onTriggered: bar.exec(s.sc + "system-sounds", String(bar.sysVol)) }   // not at every pixel of a drag
    Process { id: sysP; command: [s.sc + "system-sounds"]; running: bar.active === "sound"   // read when the menu opens
        stdout: StdioCollector { onStreamFinished: { const f = text.trim().split(" "); if (f.length === 2) { bar.sysVol = +f[0]; bar.sysMuted = f[1] === "1" } } } }
    function inputRows() {   // microphones, for the Sound and Microphone menus
        const def = Pipewire.defaultAudioSource, a = [{ sep: true }, { header: "Input" }];
        for (const n of Pipewire.nodes.values)
            if (n.audio && !n.isSink && !n.isStream) a.push({ text: n.description || n.nickname || n.name, check: def && n.id === def.id, action: () => Pipewire.preferredDefaultAudioSource = n, ctx: () => deviceCtx(n, "source") });
        if (a.length === 2) a.push({ info: "No input devices" });
        return a;
    }
    function folderRows() {
        const h = Quickshell.env("HOME"), f = (t, g, p) => ({ text: t, glyph: g, action: () => Quickshell.execDetached(["nautilus", "--new-window", p]), ctx: () => folderCtx(p) });
        return [f("Home", "\u{F02DC}", h), f("Documents", "\u{F0219}", h + "/Documents"), f("Downloads", "\u{F01DA}", h + "/Downloads"), f("Pictures", "\u{F02E9}", h + "/Pictures"), f("Trash", "\u{F01B4}", "trash:///")];
    }
    function fixedItems(name) {
        const S = s, D = dwl;
        switch (name) {
        case "system": return [
            { text: "About This Computer", action: () => term("About", "fastfetch") },
            { sep: true },
            { text: "System Settings…", action: () => openMenuAt("cc") },
            { text: "Desktop Switches", sub: [
                { text: "Mission Control", check: S.missionOn, action: () => S.deskSwitch("mission", !S.missionOn) },
                { text: "Touchpad Gestures", check: S.gesturesOn, action: () => S.deskSwitch("gestures", !S.gesturesOn) },
                { text: "Show Dock", check: S.dockOn, action: () => S.deskSwitch("dock", !S.dockOn) } ] },
            { text: "Displays", sub: [
                ...[["Monitor Above", "above", "Up", "↑"], ["Monitor Below", "below", "Down", "↓"], ["Monitor on the Left", "left", "Left", "←"], ["Monitor on the Right", "right", "Right", "→"]].map(d =>
                    ({ text: d[0], right: "⇧⌘" + d[3], disabled: Quickshell.screens.length < 2, action: () => S.run(S.sc + "displays " + d[1]) })),
                { sep: true },
                { text: "Arrange Displays…", action: () => S.run(S.sc + "displays arrange") } ] },
            { text: "Spotlight Search…", right: "⌘Space", action: () => S.spotlight("") },
            { text: "Software Update…", right: updates > 0 ? updates + (updates > 1 ? " updates" : " update") : "",
              action: () => term("Software Update", "doas pacman -Syu"),
              ctx: () => [{ text: "Update Now…", bold: true, action: () => term("Software Update", "doas pacman -Syu") }, { text: "Show List", action: () => term("Updates", "checkupdates") },
                          { text: "Check Again", action: () => { updProc.running = true } }] },
            { sep: true },
            { text: "Recent Items", sub: recentItems() },
            { sep: true },
            { text: "Force Quit…", right: "⌥⇧C", sub: procs.length ? [{ header: "Click twice to force quit" }].concat(procs.map(p => ({
                  ctx: () => procCtx(p),
                  text: p.name + "   " + p.mb + " MB", danger: confirm === "kill" + p.pid, keep: confirm !== "kill" + p.pid,
                  action: () => { if (confirm === "kill" + p.pid) S.run("kill -9 " + p.pid); else confirm = "kill" + p.pid } })))
                  : [{ text: "Nothing to quit", disabled: true }] },
            { sep: true },
            { text: "Power…", action: () => openMenuAt("power", bar.width - 300) },
            { text: "Power Management", sub: [
                { text: "Power Status (TLP)", action: () => term("TLP status", "doas tlp-stat -s -b -p | less -R") },
                { text: "RAPL Cap Status", action: () => term("rapl-cap", "systemctl status rapl-cap.service --no-pager; journalctl -u rapl-cap -n 30 --no-pager") },
                { text: "Throttled Status", action: () => term("throttled", "systemctl status throttled.service --no-pager; journalctl -u throttled -n 30 --no-pager") },
                { sep: true },
                { text: "Edit TLP Config", action: () => S.run("setsid -f " + S.toolTerm + "-T 'edit tlp' -e sudoedit /etc/tlp.d/01-power.conf") },
                { text: "Edit Throttled Config", action: () => S.run("setsid -f " + S.toolTerm + "-T 'edit throttled' -e sudoedit /etc/throttled.conf") },
                { text: "View rapl-cap Script", action: () => term("rapl-cap script", "less /usr/local/bin/rapl-cap") } ] },
            { sep: true },
            { text: "Sleep", action: () => S.run("systemctl suspend") },
            ask("Restart"),
            ask("Shut Down"),
            { sep: true },
            { text: "Lock Screen", right: "⌘L", action: () => S.run(S.sc + "lock.sh") },
            ask("Log Out"),
        ];
        case "app": {
            const n = appName(D.appid), has = D.appid !== "";
            return [
                { text: "About " + n, bold: true, disabled: true },
                { info: has ? D.title.replace(/</g, "&lt;") + "<br>app-id: " + D.appid : "No window focused" },
                { sep: true },
                { text: "Float Window", check: D.floating, right: "⌥⇧Space", disabled: !has, action: () => key(["alt", "shift"], "space") },
                { text: D.fullscreen ? "Exit Full Screen" : "Enter Full Screen", right: "F11", disabled: !has, action: () => key([], "F11") },
                { text: "Make Master", right: "⌥↩", disabled: !has, action: () => key(["alt"], "Return") },
                { sep: true },
                { text: "Hide " + n, right: appWins.length > 1 ? "" : "⌥N", disabled: !has, action: () => hide(appWins) },
                { text: "Hide Others", disabled: !otherWins.length, action: () => hide(otherWins) },
                { text: "Show All", disabled: !hiddenWins.length, action: () => { for (const t of hiddenWins) t.minimized = false } },
                { sep: true },
                // more than one window: asks for a second click, a terminal may be busy
                { text: confirm === "quit" ? "Click Again to Close " + appWins.length + " Windows" : "Quit " + n, right: appWins.length > 1 ? "" : "⌥⇧C", disabled: !has,
                  danger: confirm === "quit", keep: appWins.length > 1 && confirm !== "quit",
                  action: () => { if (appWins.length > 1 && confirm !== "quit") confirm = "quit"; else for (const t of appWins.slice()) t.close() } },
            ];
        }
        case "file": return [
            { text: "New Terminal Window", right: "⌥⇧↩", action: () => S.run("setsid -f st") },
            { text: "New Browser Window", action: () => S.run("setsid -f floorp --new-window") },
            { text: "New Private Window", action: () => S.run("setsid -f floorp --private-window") },
            { text: "Quick Terminal", right: "⌥Y", action: () => key(["alt"], "y") },
            { sep: true },
            { text: "Open…", right: "⌥U", action: () => key(["alt"], "u") },
            { text: "Open Project…", right: "⌘P", action: () => S.run(S.sc + "project") },
            { text: "Open Recent", sub: recentItems() },
            { text: "Find File…", right: "⌘F", action: () => S.spotlight("files") },
            { sep: true },
            { text: "Take Screenshot", sub: [
                { text: "Selection", glyph: "\u{F0489}", action: () => S.run(S.sc + "shot-area") },
                { text: "Window", glyph: "\u{F05AF}", action: () => S.run("sleep .4; " + S.sc + "shot-window") },
                { text: "Entire Screen", glyph: "\u{F0379}", action: () => S.run("sleep .4; " + S.sc + "shot-full") } ] },
            { text: recOn ? "Stop Recording" : "Record Screen", right: "⌘R", action: () => S.run("sleep .4; " + S.sc + "record") },
            { text: "Record Screen with Sound", disabled: recOn, action: () => S.run("sleep .4; " + S.sc + "record sound") },
            { text: "Pick a Color", right: "⌘I", action: () => S.run("sleep .4; " + S.sc + "pickcolor") },
            { text: "Draw on Screen", action: () => S.run(S.sc + "inkpane-ctl.sh toggle") },
            { sep: true },
            { text: "Close Window", right: "⌥⇧C", disabled: D.appid === "", action: () => key(["alt", "shift"], "c") },
        ];
        case "edit": {
            const st = inSt, none = D.appid === "";
            return [
                { text: "Undo", right: "⌃Z", disabled: none || st, action: () => sendKeys(["ctrl"], "z") },
                { text: "Redo", right: "⌃⇧Z", disabled: none || st, action: () => sendKeys(["ctrl", "shift"], "z") },
                { sep: true },
                { text: "Cut", right: "⌃X", disabled: none || st, action: () => sendKeys(["ctrl"], "x") },
                { text: "Copy", right: st ? "⌃⇧C" : "⌃C", disabled: none, action: () => sendKeys(st ? ["ctrl", "shift"] : ["ctrl"], "c") },
                { text: "Paste", right: st ? "⌃⇧V" : "⌃V", disabled: none, action: () => sendKeys(st ? ["ctrl", "shift"] : ["ctrl"], "v") },
                { text: "Select All", right: "⌃A", disabled: none || st, action: () => sendKeys(["ctrl"], "a") },
                { sep: true },
                { text: "Find…", right: "⌃F", disabled: none || st, action: () => sendKeys(["ctrl"], "f") },
                { sep: true },
                { text: "Clipboard History…", right: "⌘⇧M", action: () => S.spotlight("clip") },
                { text: "Clear Clipboard", action: () => S.run("wl-copy --clear; cliphist wipe 2>/dev/null") },
                { text: "Emoji & Symbols", right: "⌘;", action: () => S.spotlight("emoji") },
            ];
        }
        case "format": {   // sent as keys to the focused window, like Edit
            const off = D.appid === "" || inSt, lo = /^(libreoffice|soffice)/i.test(D.appid), docs = /Google Docs/.test(D.title);
            const f = (text, k) => ({ text: text, right: "⌃" + k.toUpperCase(), disabled: off, action: () => sendKeys(["ctrl"], k) });
            // alignment only where the keys are known: elsewhere ⌃⇧R reloads the page and ⌃⇧J opens the console
            const al = (text, k) => ({ text: text, right: (lo ? "⌃" : "⌃⇧") + k.toUpperCase(), action: () => sendKeys(lo ? ["ctrl"] : ["ctrl", "shift"], k) });
            return [
                f("Bold", "b"), f("Italic", "i"), f("Underline", "u"),
                { sep: true },
                f("Add Link…", "k"),
                { sep: true },
                { text: "Text Alignment", disabled: off || !(lo || docs), sub: [al("Align Left", "l"), al("Center", "e"), al("Align Right", "r"), al("Justify", "j")] },
                { sep: true },
                { text: "Paste and Match Style", right: lo ? "⌃⌥⇧V" : "⌃⇧V", disabled: off, action: () => sendKeys(lo ? ["ctrl", "alt", "shift"] : ["ctrl", "shift"], "v") },
            ];
        }
        case "history": {
            const a = [
                { text: "Back", right: "⌃[", action: () => sendKeys(["ctrl"], "bracketleft") },
                { text: "Forward", right: "⌃]", action: () => sendKeys(["ctrl"], "bracketright") },
                { sep: true }, { header: "Recently Visited" }];
            for (const v of visited) a.push({ text: short(v.title), action: () => openUrl(v.url), ctx: () => linkCtx(v.url, v.title) });
            if (!visited.length) a.push({ info: "Nothing yet" });
            a.push({ sep: true },
                { text: "History Sidebar", right: "⌃H", action: () => sendKeys(["ctrl"], "h") },
                { text: "Show Full History", right: "⌃⇧H", action: () => sendKeys(["ctrl", "shift"], "h") },
                { text: "Clear Recent History…", right: "⌃⇧⌦", action: () => sendKeys(["ctrl", "shift"], "Delete") });
            return a;
        }
        case "bookmarks": {
            const a = [
                { text: "Bookmark This Tab…", right: "⌃D", action: () => sendKeys(["ctrl"], "d") },
                { text: "Bookmark All Tabs…", right: "⌃⇧D", action: () => sendKeys(["ctrl", "shift"], "d") },
                { sep: true },
                { text: "Bookmark Manager", right: "⌃⇧O", action: () => sendKeys(["ctrl", "shift"], "o") },
                { text: "Bookmarks Sidebar", right: "⌃B", action: () => sendKeys(["ctrl"], "b") },
                { text: "Show or Hide Bookmarks Bar", right: "⌃⇧B", action: () => sendKeys(["ctrl", "shift"], "b") }];
            const row = m => ({ text: short(m.title || m.url), action: () => openUrl(m.url), ctx: () => linkCtx(m.url, m.title) }), folders = {};
            for (const m of marks) (folders[m.folder] = folders[m.folder] || []).push(row(m));
            const bar1 = folders.toolbar || []; delete folders.toolbar;
            if (bar1.length) a.push({ sep: true }, ...bar1);
            const nice = { menu: "Bookmarks Menu", unfiled: "Other Bookmarks", mobile: "Mobile Bookmarks" };
            if (Object.keys(folders).length) a.push({ sep: true });
            for (const f in folders) a.push({ text: nice[f] || f, sub: folders[f] });
            return a;
        }
        case "profiles": {
            const a = profiles.map((p, i) => ({ text: p.charAt(0).toUpperCase() + p.slice(1), check: i === 0, action: () => Quickshell.execDetached(["floorp", "-P", p]) }));
            a.push({ sep: true }, { text: "Manage Profiles…", action: () => openUrl("about:profiles") });
            return a;
        }
        case "tab": return [
            { text: "New Tab", right: "⌃T", action: () => sendKeys(["ctrl"], "t") },
            { text: "Reopen Closed Tab", right: "⌃⇧T", action: () => sendKeys(["ctrl", "shift"], "t") },
            { sep: true },
            { text: "Next Tab", right: "⌃⇟", action: () => sendKeys(["ctrl"], "Next") },
            { text: "Previous Tab", right: "⌃⇞", action: () => sendKeys(["ctrl"], "Prior") },
            { text: "Move Tab Right", right: "⌃⇧⇟", action: () => sendKeys(["ctrl", "shift"], "Next") },
            { text: "Move Tab Left", right: "⌃⇧⇞", action: () => sendKeys(["ctrl", "shift"], "Prior") },
            { sep: true },
            { text: "Mute or Unmute Tab", right: "⌃M", action: () => sendKeys(["ctrl"], "m") },
            { text: "Reload", right: "⌃R", action: () => sendKeys(["ctrl"], "r") },
            { sep: true },
            { text: "Close Tab", right: "⌃W", action: () => sendKeys(["ctrl"], "w") },
        ];
        case "play": {
            const p = player, a = [{ switchRow: "Now Playing", title: true, right: p ? p.identity : "" }, { sep: true }];
            if (!p) return a.concat([{ info: "Nothing is playing" }, { sep: true },
                { text: "Spotify", right: "⌘S", action: () => S.run(S.toolTerm + "-e ncspot") },
                { text: "Music", right: "⌘⇧S", action: () => S.run(S.toolTerm + "-e sh -c 'systemctl --user start mpd; exec rmpc'") }]);
            a.push({ info: "<b>" + plain(p.trackTitle || p.identity) + "</b>" + (p.trackArtist ? "<br>" + plain(p.trackArtist) : ""), ctx: () => [
                    { text: "Show " + (p.identity || "Player"), bold: true, disabled: !p.canRaise, action: () => p.raise() },
                    { sep: true }, copyRow("Title", p.trackTitle), copyRow("Artist", p.trackArtist), copyRow("Link", p.metadata["xesam:url"]),
                    { sep: true }, { text: "Quit " + (p.identity || "Player"), danger: true, disabled: !p.canQuit, action: () => p.quit() }] }, { sep: true },
                { text: p.isPlaying ? "Pause" : "Play", glyph: p.isPlaying ? "\u{F03E4}" : "\u{F040A}", keep: true, disabled: !p.canTogglePlaying, action: () => p.togglePlaying() },
                { text: "Next", glyph: "\u{F04AD}", keep: true, disabled: !p.canGoNext, action: () => p.next() },
                { text: "Previous", glyph: "\u{F04AE}", keep: true, disabled: !p.canGoPrevious, action: () => p.previous() });
            return a;
        }
        case "help": {
            const q = bar.pop.query.trim().toLowerCase();
            if (!q) return [
                { text: "Keyboard Shortcuts", action: () => term("dwl shortcuts", "grep -E '^\\s*\\{(MODKEY|SUPKEY|WLR_MODIFIER)' ~/.config/src/dwl/config.h | sed 's/^ *//' | less") },
                { text: "dwl Manual", action: () => term("dwl manual", "man dwl") },
                { text: "Theme Change Log", action: () => term("changes", "less ~/.local/share/config-history/CHANGES-2026-12-21.md") },
            ];
            const hits = allItems().filter(h => (h.d.text + " " + h.path).toLowerCase().includes(q)).slice(0, 14);
            if (!hits.length) return [{ info: "No results for “" + bar.pop.query + "”" }];
            const a = [{ header: "Menu Items" }];
            for (const h of hits) a.push({ text: h.d.text, right: h.path, action: h.d.action, ctx: h.d.ctx });
            return a;
        }
        case "window": {
            const a = [
                { text: "Minimize", right: "⌥N", disabled: D.appid === "", action: () => key(["alt"], "n") },
                { text: "Zoom", right: "⌥↩", disabled: D.appid === "", action: () => key(["alt"], "Return") },
                { text: "Float Window", check: D.floating, right: "⌥⇧Space", disabled: D.appid === "", action: () => key(["alt", "shift"], "space") },
                { text: "Restore Minimized", right: "⌥⇧N", action: () => key(["alt", "shift"], "n") },
                { text: D.fullscreen ? "Exit Full Screen" : "Enter Full Screen", right: "F11", disabled: D.appid === "", action: () => key([], "F11") },
                { sep: true },
                { text: "Mission Control", right: "⌘↑", disabled: !S.missionOn, action: () => key(["logo"], "Up") },
                { text: "Focus Next", right: "⌥J", action: () => key(["alt"], "j") },
                { text: "Focus Previous", right: "⌥K", action: () => key(["alt"], "k") },
                { sep: true },
                { text: "More in Master", right: "⌥I", action: () => key(["alt"], "i") },
                { text: "Fewer in Master", right: "⌥D", action: () => key(["alt"], "d") },
                { text: "Grow Master", right: "⌥L", action: () => key(["alt"], "l") },
                { text: "Shrink Master", right: "⌥H", action: () => key(["alt"], "h") },
                { sep: true },
            ];
            const sub = [];
            for (let i = 0; i < D.tags.length; i++)
                sub.push({ text: "Desktop " + (i + 1), check: i === curTag, right: "⌥⇧" + (i + 1),
                           action: () => D.send("clienttag " + (1 << i)) });
            sub.push({ sep: true }, { text: "All Desktops", right: "⌥⇧0", action: () => D.send("clienttag " + ((1 << D.tags.length) - 1)) });
            a.push({ text: "Move to Desktop", disabled: D.appid === "", sub: sub });
            const open = allWins.filter(t => !t.minimized), away = hiddenWins;   // every open window, as on a Mac
            if (open.length + away.length) a.push({ sep: true }, ...open.concat(away).slice(0, 14).map(winRow));
            return a;
        }
        case "view": return [
            { header: "Layout" },
            { text: "Spiral", glyph: "\u{F0574}", check: D.symbol.startsWith("[@]"), action: () => D.send("layout [@]") },
            { text: "Dwindle", glyph: "\u{F0E6B}", check: D.symbol.startsWith("[\\]"), action: () => D.send("layout [\\]") },
            { text: "Tile", glyph: "\u{F0570}", check: D.symbol.startsWith("[]="), action: () => D.send("layout []=") },
            { text: "Floating", glyph: "\u{F05AF}", check: D.symbol.startsWith("><>"), action: () => D.send("layout ><>") },
            { text: "Monocle", glyph: "\u{F0293}", check: D.symbol.startsWith("[M]"), action: () => D.send("layout [M]") },
            { sep: true },
            { text: "Next Layout", action: () => S.run(S.home + "/.local/bin/dwl-cyclelayout") },
            { text: "Previous Layout", action: () => S.run(S.home + "/.local/bin/dwl-cyclelayout -p") },
            { sep: true },
            { text: S.barVisible ? "Hide Menu Bar" : "Show Menu Bar", right: "⌥B", action: () => S.barVisible = !S.barVisible },
        ];
        case "go": {
            const a = [{ header: "Desktops" }];
            for (let i = 0; i < D.tags.length; i++) {
                const t = D.tags[i];
                a.push({ text: "Desktop " + (i + 1) + (t.c ? "   ·  " + t.c + (t.c > 1 ? " windows" : " window") : ""),
                         check: t.s === 1, right: "⌥" + (i + 1), action: () => D.view(i), ctx: () => [
                             { text: "Go to Desktop " + (i + 1), bold: true, action: () => D.view(i) },
                             { text: t.s === 1 ? "Stop Showing It Here" : "Show Together with This One", disabled: i === curTag, action: () => D.toggleview(i) },
                             { sep: true }, { text: "Move Front Window There", disabled: D.appid === "" || i === curTag, action: () => D.send("clienttag " + (1 << i)) }] });
            }
            a.push({ sep: true }, { text: "Show All Desktops", right: "⌥0", action: () => D.send("view " + ((1 << D.tags.length) - 1)) });
            return a;
        }
        case "cpu": return [
            { header: "CPU   " + S.cpu_.text }, { info: Theme.pango(S.cpu_.tip), mono: true },
            { sep: true }, { header: "Busiest Now" }, ...procRows(busy, p => p.pct + "%"),
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run(S.toolTerm + "-e btop") } ];
        case "temp": return [
            { header: "Temperature   " + S.temp_.text }, { info: Theme.pango(S.temp_.tip) },
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run(S.toolTerm + "-e btop") } ];
        case "ram": return [
            { header: "Memory   " + S.ram_.text }, { info: Theme.pango(S.ram_.tip) },
            { sep: true }, { header: "Most Memory" }, ...procRows(procs.slice(0, 6), p => p.mb + " MB"),
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run(S.toolTerm + "-e btop") } ];
        case "gpu": return [
            { header: "GPU   " + S.gpu_.text }, { info: Theme.pango(S.gpu_.tip) },
            { sep: true }, { text: "Open GPU Monitor (intel_gpu_top)", action: () => S.run(S.toolTerm + "-e $HOME/.local/bin/gpu-monitor") } ];
        case "stats": return [
            { header: "Activity" },
            { text: "CPU", glyph: "\u{F0EE0}", right: S.cpu_.text, disabled: false, action: () => S.run(S.toolTerm + "-e btop") },
            { text: "Temperature", glyph: "\u{F050F}", right: S.temp_.text, action: () => S.run(S.toolTerm + "-e btop") },
            { text: "Memory", glyph: "\u{F035B}", right: S.ram_.text, action: () => S.run(S.toolTerm + "-e btop") },
            { text: "GPU", glyph: "\u{F08AE}", right: S.gpu_.text, action: () => S.run(S.toolTerm + "-e btop") },
            { sep: true },
            { info: Theme.pango(S.cpu_.tip), mono: true },
            { sep: true },
            { info: Theme.pango(S.temp_.tip) },
            { sep: true },
            { text: "Open Activity Monitor (btop)", action: () => S.run(S.toolTerm + "-e btop") },
        ];
        case "inkpane": return [
            { switchRow: "Inkpane", on: false, action: () => { bar.pop.visible = false; S.run(S.sc + "inkpane-ctl.sh toggle") } },
            { sep: true },
            { text: "Draw on Screen", right: "toggle", action: () => S.run(S.sc + "inkpane-ctl.sh toggle") },
            { text: "Back to Drawing", action: () => S.run(S.sc + "inkpane-ctl.sh on") },
            { text: "Close and Clear", action: () => S.run(S.sc + "inkpane-ctl.sh off") },
            { sep: true },
            { text: "Quit Inkpane", action: () => S.run(S.sc + "inkpane-ctl.sh quit") },
            { text: "Kill Inkpane", danger: true, action: () => S.run(S.sc + "inkpane-ctl.sh kill") },
        ];
        case "rec": return [
            { switchRow: sharing ? "Recording or Sharing" : camOn ? "Camera in Use" : "Not Recording", title: true },
            { sep: true }, { header: "Screen · Mic · Camera" },
            { info: Theme.pango(S.rec_.tip) },
            { sep: true }, { header: "Screenshot" },
            { text: "Capture Selection", glyph: "\u{F0489}", action: () => S.run(S.sc + "shot-area"), ctx: () => shotCtx("shot-area") },
            { text: "Capture Window", glyph: "\u{F05AF}", action: () => S.run("sleep .4; " + S.sc + "shot-window"), ctx: () => shotCtx("shot-window") },
            { text: "Capture Entire Screen", glyph: "\u{F0379}", action: () => S.run("sleep .4; " + S.sc + "shot-full"), ctx: () => shotCtx("shot-full") },
        ];
        case "mic": return [
            { switchRow: micOn ? "Microphone in Use" : "Microphone Idle", title: true },
            { sep: true },
            { info: Theme.pango(S.mic_.tip) },
            { sep: true },
            { switchRow: "Microphone", plain: true, on: !micMuted, action: () => S.run("pactl set-source-mute @DEFAULT_SOURCE@ toggle") },
            ...inputRows(),
            { sep: true },
            { text: "Input Settings…", action: () => S.run("pavucontrol -t 4") },
        ];
        case "display": return [
            { switchRow: "Display", title: true },
            { slider: +S.light_.text || 0, glyph: "\u{F00DF}", move: v => S.setLight(v), ctx: () => levels(v => S.setLight(v)) },
            { sep: true },
            { text: "Brighter", right: "+5%", keep: true, action: () => S.setLight(+S.light_.text + 5) },
            { text: "Dimmer", right: "−5%", keep: true, action: () => S.setLight(+S.light_.text - 5) },
            { sep: true },
            { text: "Night Shift", check: S.nightOn, right: "⌘⇧H", keep: true, action: () => S.setNight(!S.nightOn) },
            { text: "Night Shift Warmth", sub: [["Less Warm", 5200], ["Medium", 4200], ["More Warm", 3400]].map(w => ({ text: w[0], action: () => S.run(S.sc + "nightshift warm " + w[1] + "; " + S.sc + "nightshift on") })) },
            { text: "Panel Color Correction", right: "⌘H", action: () => key(["logo"], "h") },
        ];
        case "sound": {
            const a = [
                { switchRow: "Sound", on: !S.volMuted, action: () => { if (S.sink) S.sink.muted = !S.sink.muted } },
                { slider: S.volMuted ? 0 : S.volPct, glyph: volGlyph, move: v => S.setVol(Math.round(v)), ctx: () => levels(v => S.setVol(v)) },
                { sep: true }, { header: "Volume of Each Source" }, ...windowRows(),
                { sep: true }, { header: "Output" },
            ];
            const def = Pipewire.defaultAudioSink;
            for (const n of Pipewire.nodes.values)
                if (n.isSink && !n.isStream && n.audio)
                    a.push({ text: n.description || n.nickname || n.name, check: def && n.id === def.id,
                             action: () => Pipewire.preferredDefaultAudioSink = n, ctx: () => deviceCtx(n, "sink") });
            a.push(...inputRows());
            a.push({ sep: true }, { text: "Sound Settings…", action: () => S.run("pavucontrol") });
            return a;
        }
        case "focus": return [
            { switchRow: "Focus", on: S.focusOn, action: () => S.setFocus(!S.focusOn) },
            { info: !S.focusOn ? "Hides notifications. They wait in the Notification Center." : S.focusUntil > 0 ? "On until " + Qt.formatDateTime(new Date(S.focusUntil), "ddd h:mm AP") : "On until you turn it off" },
            { sep: true },
            { text: "For 1 Hour", action: () => S.focusFor(60) },
            { text: "For 3 Hours", action: () => S.focusFor(180) },
            { text: "Until Tomorrow Morning", action: () => { const d = new Date(); if (d.getHours() >= 7) d.setDate(d.getDate() + 1); d.setHours(7, 0, 0, 0); S.focusFor((d - Date.now()) / 60000) } },
        ];
        case "kb": return [
            { header: "Input Source" },
            { text: "U.S.", glyph: "\u{F030C}", check: kbText === "us", action: () => { if (kbText !== "us") S.run(S.sc + "toggle-layout.sh") } },
            { text: "Arabic", glyph: "\u{F030C}", check: kbText !== "us", action: () => { if (kbText === "us") S.run(S.sc + "toggle-layout.sh") } },
            { sep: true },
            { text: "Switch Input Source", right: "R⌃ R⇧", action: () => S.run(S.sc + "toggle-layout.sh") },
        ];
        case "power": {
            const modeName = { ac: "Power Adapter", battery: "Battery", saver: "Low Power" }[pw.mode] || "";
            return [
                { switchRow: "Power", title: true, right: modeName },
                { sep: true }, { header: "Energy Mode" },
                { text: "Automatic", check: !pw.saver, keep: true, action: () => setSaver(false) },
                { text: "Low Power", check: pw.saver, keep: true, action: () => setSaver(true) },
                { info: powerText },
                { info: "Now: " + pw.threads + " threads, up to " + pw.ghz + " GHz, turbo " + (pw.turbo ? "on" : "off") },
                { sep: true }, { header: "Turn Off" },
                { switchRow: "Wi‑Fi", plain: true, on: S.wifiOn, action: () => S.setWifi(!S.wifiOn) },
                { switchRow: "Bluetooth", plain: true, on: S.btOn, action: () => S.setBt(!S.btOn) },
                { switchRow: "Microphone", plain: true, on: !micMuted, action: () => S.run("pactl set-source-mute @DEFAULT_SOURCE@ toggle") },
                { switchRow: "Sound", plain: true, on: !S.volMuted, action: () => { if (S.sink) S.sink.muted = !S.sink.muted } },
                { sep: true },
                { text: "Power Details", sub: [
                    { text: "Power Status (TLP)", action: () => term("TLP status", "doas tlp-stat -s -b -p | less -R") },
                    { text: "RAPL Cap Status", action: () => term("rapl-cap", "systemctl status rapl-cap.service --no-pager; journalctl -u rapl-cap -n 30 --no-pager") },
                    { text: "Throttled Status", action: () => term("throttled", "systemctl status throttled.service --no-pager; journalctl -u throttled -n 30 --no-pager") },
                    { text: "Powertop", action: () => S.run(S.toolTerm + "-e doas powertop") } ] },
                { sep: true },
                { text: "Lock Screen", action: () => S.run(S.sc + "lock.sh") },
                { text: "Sleep", action: () => S.run("systemctl suspend") },
                { sep: true },
                ask("Restart"),
                ask("Shut Down"),
                ask("Log Out"),
            ];
        }
        case "battery": {
            const t = S.bat_.tip, rate = (t.match(/Rate:\s*([\d.]+\s*W)/) || [])[1] || "—";
            const left = (t.match(/(\d+h\d*m?|\d+m)\s*remaining/) || [])[1];
            const a = [{ switchRow: "Battery", title: true, right: batPct + "%" },
                       { info: "Power Source: " + (charging ? "Power Adapter" : "Battery") },
                       { info: left ? (filling ? "Full in " : "Time remaining: ") + left : filling ? "Charging" : charging ? (batPct >= 99 ? "Fully charged" : "Not charging") : "On battery" },
                       ...(rate === "—" ? [] : [{ info: (filling ? "Charging at " : "Using ") + rate }]),
                       { sep: true }, { header: "Batteries" }];
            for (const l of t.split("\n")) if (/^BAT\d/.test(l)) {
                const m = l.match(/^(BAT\d)\s*\((\w+)\):\s*(\d+%)\s*\[(.*)\]/);
                a.push(m ? { text: m[2] + " (" + m[1] + ")", right: m[3] + "  ·  " + m[4], ctx: () => batteryCtx(m[1]) } : { info: l });
            }
            if (!charging) a.push({ sep: true }, { header: "Using Significant Energy" },
                ...(!hungry ? [{ info: "Measuring…" }] : !hungry.length ? [{ info: "No Apps Using Significant Energy" }]
                    : hungry.map(h => ({ text: appName(h.name), right: h.pct + "% CPU", action: () => S.run(S.toolTerm + "-e btop"), ctx: () => [
                        { text: "Quit", action: () => exec("sh", "-c", 'for p in $(pgrep -u "$(id -u)"); do e=$(readlink "/proc/$p/exe"); e=${e% (deleted)}; [ "${e##*/}" = "$1" ] && kill "$p"; done', "sh", h.name) },
                        { sep: true }, { text: "Open Activity Monitor", action: () => S.run(S.toolTerm + "-e btop") }] }))));
            a.push({ sep: true },
                   { text: "Open Powertop Monitor", action: () => S.run(S.toolTerm + "-e doas powertop") },
                   { text: "Power Status (TLP)", action: () => term("TLP status", "doas tlp-stat -s -b -p | less -R") },
                   { sep: true },
                   { text: "Sleep", action: () => S.run("systemctl suspend") },
                   { sep: true },
                   { switchRow: "Low Power Mode", plain: true, on: pw.saver, action: () => setSaver(!pw.saver) },
                   { info: powerText },
                   { sep: true }, { text: "Power…", action: () => openMenuAt("power", bar.width - 300) });
            return a;
        }
        case "bt": {
            const a = [{ switchRow: S.btBusy ? "Bluetooth  …" : "Bluetooth", on: btData.on, action: () => {
                if (S.btBusy) return;
                btData = { on: !btData.on, devices: [] }; S.setBt(btData.on); } }];
            if (btData.on) {
                const mine = btData.devices.filter(d => d.paired), near = btData.devices.filter(d => !d.paired);
                const row = d => ({ text: d.name, glyph: d.connected ? "\u{F00B1}" : "\u{F00AF}", check: d.connected, right: d.connected ? (d.battery ? d.battery + "%  ·  " : "") + "Connected" : "", ctx: () => btCtx(d),
                                    action: () => btRun(d.connected ? "disconnect" : "connect", d) });
                a.push({ sep: true }, { header: "My Devices" });
                if (!mine.length) a.push({ info: "No paired devices" });
                a.push(...mine.map(row));
                if (near.length) a.push({ sep: true }, { header: "Nearby Devices" }, ...near.slice(0, 8).map(row));
                a.push({ sep: true }, { text: btScanning ? "Scanning…" : "Scan for Devices", keep: true, disabled: btScanning,
                                        action: () => { btScanning = true; S.run(mb + "bt-connect.sh scan"); btScanT.restart() } });
                if (mine.length) a.push({ text: "Forget Device", sub: mine.map(d => ({ text: d.name, action: () => btRun("forget", d) })) });
            }
            a.push({ sep: true }, { text: "Bluetooth in Terminal…", action: () => S.run("setsid -f $HOME/.local/bin/bt-tui " + S.toolTerm.slice(3)) });
            return a;
        }
        case "wifi": {
            const N = S.wifiNet_, a = [{ switchRow: "Wi‑Fi", on: S.wifiOn, action: () => { S.setWifi(!S.wifiOn); N.soon() } }];
            if (!S.wifiOn) return a;
            const row = n => ({ text: n.ssid, glyph: ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"][Math.min(4, n.bars)],
                                right: n.sec === "open" ? "" : "\u{F033E}", check: n.on, bold: n.on, action: () => N.join(n), ctx: () => wifiCtx(n) });
            const known = N.nets.filter(n => n.known), other = N.nets.filter(n => !n.known && n.ssid);
            if (known.length) a.push({ sep: true }, { header: known.length > 1 ? "Known Networks" : "Known Network" }, ...known.map(row));
            if (other.length) a.push({ sep: true }, { header: "Other Networks" }, ...other.slice(0, 9).map(row));
            if (!N.nets.length) a.push({ info: "Searching…" });
            a.push({ sep: true }, { text: "Join Other Network…", action: () => N.joinHidden() },
                   { text: N.scanning ? "Searching…" : "Search Again", keep: true, disabled: N.scanning, action: () => N.scan() });
            const on = N.nets.find(n => n.on);
            if (on) a.push({ text: "Disconnect from “" + on.ssid + "”", action: () => N.disconnect() });
            if (known.length) a.push({ text: "Forget a Network", sub: known.map(n => ({ text: n.ssid, danger: true, action: () => N.forget(n) })) });
            if (s.wifi_.cls === "connected") a.push({ sep: true }, { info: Theme.pango(s.wifi_.tip) });
            return a;
        }
        }
        return [];
    }

    Process {
        id: btProc; command: [bar.mb + "bt-list.sh"]
        stdout: StdioCollector { onStreamFinished: { try { bar.btData = JSON.parse(text) } catch (e) {} } }
    }
    property var pw: ({ mode: "", saver: false, turbo: false, threads: 8, ghz: 0, hibernate: false })
    readonly property bool lowPower: pw.saver || pw.mode === "saver"
    // what Low Power does here, in the state it is in now (limits: /usr/local/bin/rapl-cap, /etc/tlp.d/01-power.conf)
    readonly property string powerText: pw.saver && pw.mode === "ac" ? "Waiting: it has no effect on the power adapter and starts when you unplug."
        : pw.mode === "saver" && !pw.saver ? "On by itself, because the battery is at 30% or less."
        : "Longer battery life, slower computer: half the CPU threads (4 of 8), slower graphics, and apps draw 30 times a second instead of 60."
    function refreshPower() { pwProc.running = true }
    Process { id: pwProc; command: [bar.mb + "power-state.sh"]
        stdout: StdioCollector { onStreamFinished: { try { bar.pw = JSON.parse(text) } catch (e) {} } } }
    Timer { id: pwLater; interval: 3500; onTriggered: pwProc.running = true }   // rapl-cap waits 2 s for TLP
    function setSaver(on) { s.run("doas sh -c '" + (on ? "touch" : "rm -f") + " /run/power-saver; /usr/local/bin/rapl-cap'"); 
        pw = Object.assign({}, pw, { saver: on, mode: pw.mode === "ac" ? "ac" : on ? "saver" : "battery" }); pwLater.restart() }
    property bool btScanning: false
    Timer { id: btScanT; interval: 6500; onTriggered: { bar.btScanning = false; btProc.running = true } }
    Timer { id: btLater; interval: 2500; property int n: 0; onTriggered: { btProc.running = true; s.bt_.refresh(); if (++n < 5) restart() } }
    Connections { target: s; function onBtBusyChanged() { if (!s.btBusy) btProc.running = true } }

    PanelWindow {   // click outside an open menu closes it (macOS swallows that click too)
        screen: bar.screen; visible: bar.active !== "" && bar.active !== "cc"
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: bar.height
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: bar.pop.visible = false }
    }
    MacMenu { id: menuA; screen: bar.screen; bar: bar; property string name: ""
        items: name === "" ? [] : bar.items(name); onDismissed: bar.menuGone(menuA) }
    MacMenu { id: menuB; screen: bar.screen; bar: bar; property string name: ""
        items: name === "" ? [] : bar.items(name); onDismissed: bar.menuGone(menuB) }
    function menuGone(m) { m.name = ""; if (pop === m && !switching) active = "" }
    property var pop: menuA              // the one in use
    property bool switching: false

    // ---------- the strip ----------
    // MacShell-style glass strip: milky tint, specular sheen, bright top rim, dark bottom edge
    // macOS Tahoe: the menu bar is clear, the wallpaper shows through; a faint shade keeps white text readable
    // Liquid glass strip, tinted by the live colour scheme (Theme animates every change)
    Rectangle {   // scheme-tinted body, mostly clear
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(Theme.bg.r * 0.25, Theme.bg.g * 0.25, Theme.bg.b * 0.25, 0.70) }
            GradientStop { position: 0.6; color: Qt.rgba(Theme.accent.r * 0.10, Theme.accent.g * 0.10, Theme.accent.b * 0.12, 0.66) }
            GradientStop { position: 1; color: Qt.rgba(Theme.accent.r * 0.2, Theme.accent.g * 0.2, Theme.accent.b * 0.2, 0.62) }
        }
    }
    Rectangle {   // glossy specular band on the upper half
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: parent.height * 0.55
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.10) }
            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.0) }
        }
    }
    Rectangle {   // bright top rim
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1; color: Qt.rgba(Theme.glow.r, Theme.glow.g, Theme.glow.b, 0.35)
    }
    Rectangle {   // bottom hairline in the accent, like the glass edge catching the wallpaper
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.0) }
            GradientStop { position: 0.5; color: Qt.rgba(Theme.bright.r, Theme.bright.g, Theme.bright.b, 0.45) }
            GradientStop { position: 1; color: Qt.rgba(Theme.accent2.r, Theme.accent2.g, Theme.accent2.b, 0.0) }
        }
    }

    MouseArea { anchors.fill: parent; onPressed: { s.widgetsOpen = s.spotOpen = false; if (bar.active === "cc") s.ccOpen = false; else bar.pop.visible = false } }

    // ---------- left ----------
    Row {
        id: left
        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 0
        BarItem { bar: bar; menu: "system"; glyph: "\u{F033D}"; glyphSize: 16 }   // penguin = Apple menu
        BarItem { bar: bar; menu: "app"; label: bar.appName(dwl.appid); bold: true }
        BarItem { bar: bar; menu: "file"; label: "File" }
        BarItem { bar: bar; menu: "edit"; label: "Edit" }
        BarItem { bar: bar; menu: "format"; label: "Format"; visible: bar.formats }
        BarItem { bar: bar; menu: "view"; label: "View" }
        BarItem { bar: bar; menu: "history"; label: "History"; visible: bar.browser }       // only while the browser is in front
        BarItem { bar: bar; menu: "bookmarks"; label: "Bookmarks"; visible: bar.browser }
        BarItem { bar: bar; menu: "profiles"; label: "Profiles"; visible: bar.browser }
        BarItem { bar: bar; menu: "tab"; label: "Tab"; visible: bar.browser }
        // the app's own menus (appmenus.js), up to three. Fixed places: titles made on the fly lose the glass highlight
        BarItem { bar: bar; label: bar.extraTitles[0] ?? ""; menu: label ? "x:" + label : ""; visible: label !== "" }
        BarItem { bar: bar; label: bar.extraTitles[1] ?? ""; menu: label ? "x:" + label : ""; visible: label !== "" }
        BarItem { bar: bar; label: bar.extraTitles[2] ?? ""; menu: label ? "x:" + label : ""; visible: label !== "" }
        BarItem { bar: bar; menu: "go"; label: "Go" }
        BarItem { bar: bar; menu: "window"; label: "Window" }
        BarItem { bar: bar; menu: "help"; label: "Help" }
        BarItem { bar: bar; menu: "inkpane"; label: "Draw"; direct: true   // click: draw on/off, right click: Inkpane menu
                  onLeft: () => { bar.closeMenu(); s.run(s.sc + "inkpane-ctl.sh toggle") }
                  onMiddle: () => s.run(s.sc + "inkpane-ctl.sh on") }
    }

    // ---------- right: menu extras ----------
    Row {
        id: right
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 0

        Repeater {   // apps' own tray icons
            model: SystemTray.items
            delegate: Item {
                id: trayItem
                required property var modelData
                visible: !/^(claude|chatgpt)/i.test(modelData.id)   // no AI icons in the bar
                implicitWidth: 28; implicitHeight: 24
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.fill: parent; radius: 6; color: Qt.rgba(1, 1, 1, 0.12); visible: tm.containsMouse }
                Image { anchors.centerIn: parent; width: 16; height: 16; sourceSize: Qt.size(32, 32); source: modelData.icon }
                QsMenuAnchor { id: tmenu; menu: trayItem.modelData.menu; anchor.window: bar
                    anchor.rect.x: trayItem.mapToItem(null, 0, 0).x; anchor.rect.y: bar.height }
                MouseArea {
                    id: tm; anchors.fill: parent; hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onEntered: bar.showTip(trayItem, modelData.tooltipTitle || modelData.title || modelData.id)
                    onExited: bar.hideTip()
                    onClicked: m => {
                        bar.hideTip();
                        if (m.button === Qt.MiddleButton) modelData.secondaryActivate();
                        else if (m.button === Qt.RightButton || modelData.onlyMenu) { if (modelData.hasMenu) tmenu.open() }
                        else modelData.activate();
                    }
                }
            }
        }
        Sep {}
        // Activity, spread out: each reading is its own menu extra
        BarItem { bar: bar; menu: "cpu"; glyph: "\u{F0EE0}"; glyphSize: 14; label: s.cpu_.text; tip: "CPU" }
        BarItem { bar: bar; menu: "temp"; glyph: "\u{F050F}"; glyphSize: 14; label: s.temp_.text; tip: "Temperature"
                  tint: s.temp_.cls === "critical" ? Theme.red : Theme.fg }
        BarItem { bar: bar; menu: "ram"; glyph: "\u{F035B}"; glyphSize: 14; label: s.ram_.text; tip: "Memory" }
        BarItem { bar: bar; menu: "gpu"; glyph: "\u{F08AE}"; glyphSize: 14; label: s.gpu_.text; tip: "GPU" }
        // recording: always shown. Grey ring = nobody sees the screen; purple tile = it is recorded or shared.
        // The camera has its own sign: the green dot beside Control Center
        BarItem {
            bar: bar; menu: "rec"
            Item {
                visible: !bar.sharing; width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.fill: parent; radius: 7; color: "transparent"; border.color: Theme.dim; border.width: 1.5 }
                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: Theme.dim }
            }
            Tile { visible: bar.sharing; glyph: "\u{F1A5B}" }
        }
        // microphone: always shown. Flat line = idle; orange pill with moving wave = an app is using the mic
        BarItem {
            bar: bar; menu: "mic"
            Rectangle {
                width: 34; height: 17; radius: 8.5; anchors.verticalCenter: parent.verticalCenter
                color: bar.micOn ? Theme.orange : "transparent"
                border.color: bar.micOn ? "transparent" : Qt.rgba(1, 1, 1, 0.25)
                Behavior on color { ColorAnimation { duration: 200 } }
                Image { anchors.centerIn: parent; width: 24; height: 14; sourceSize: Qt.size(48, 28); cache: false
                        opacity: bar.micOn ? 1 : 0.55
                        source: Theme.icon(bar.micOn ? "wave" + s.mic_.cls.slice(1) : "wave") + "?" + Theme.rev }
            }
        }
        Sep {}
        BarItem {   // purple while this desktop has windows to choose from
            bar: bar; visible: s.missionOn; tip: "Mission Control"; onLeft: () => { bar.closeMenu(); bar.sendKeys(["logo"], "Up") }
            Tile { glyph: "\u{F05B2}"; on: bar.windowsHere > 1 }
        }
        BarItem {   // only with a second monitor: the pointer goes there, and the shortcuts and the Dock with it
            bar: bar; visible: Quickshell.screens.length > 1; glyph: "\u{F037A}"; glyphSize: 16
            tip: "Switch to the other monitor"
            onLeft: () => { bar.closeMenu(); bar.dwl.send("nextmon") }
        }
        BarItem { bar: bar; menu: "focus"; direct: true   // click: on/off, right click: for how long
                  glyph: "\u{F0F65}"; glyphSize: 15; tint: s.focusOn ? "#a79bff" : Theme.fg
                  tip: s.focusOn ? "Focus is on: notifications are hidden\nClick to turn it off, right click for a time" : "Focus\nClick to hide notifications, right click for a time"; onLeft: () => s.setFocus(!s.focusOn) }
        BarItem { bar: bar; menu: "play"; glyph: bar.player?.isPlaying ? "\u{F03E6}" : "\u{F040D}"; glyphSize: 16
                  onMiddle: () => bar.player?.togglePlaying() }
        BarItem { bar: bar; menu: "sound"; glyph: bar.volGlyph; glyphSize: 16
                  onRight: () => s.run("pavucontrol"); onMiddle: () => { if (s.sink) s.sink.muted = !s.sink.muted }
                  onWheelUp: () => s.setVol(s.volPct + 5); onWheelDown: () => s.setVol(s.volPct - 5) }
        BarItem { bar: bar; menu: "bt"; glyph: s.bt_.cls === "off" ? "\u{F00B2}" : /connected/.test(s.bt_.cls) ? "\u{F00B1}" : "\u{F00AF}"; glyphSize: 15
                  tint: s.bt_.cls === "off" ? Theme.dim : Theme.fg }
        BarItem {   // battery drawn like macOS: percent, then the cell
            bar: bar; menu: "battery"; label: bar.batPct + "%"
            onHover: () => s.bat_.refresh()
            tip: {
                const t = s.bat_.tip, w = (t.match(/Rate:\s*([\d.]+\s*W)/) || [])[1] || "—";
                const left = (t.match(/(\d+h\d*m?|\d+m)\s*(remaining|until full|to full)/) || []);
                const bats = t.split("\n").filter(l => /^BAT\d/.test(l)).map(l => "  " + l.replace(/\s*\[.*\]/, "")).join("\n");
                return "<b>" + (bar.filling ? "Charging" : bar.charging ? "Plugged in, not charging" : "On battery") + (w === "—" ? "" : "  ·  " + w + " now") + "</b>\n" + bats
                       + "\n" + (left[1] ? (bar.filling ? "Full in " : "Time left: ") + left[1] : (t.match(/battery: (~\d+h\d+m)/) || [])[1] ? "On battery it would last " + t.match(/battery: (~\d+h\d+m)/)[1] : t.split("\n")[0]);
            }
            tint: s.bat_.cls === "critical" ? Theme.red : Theme.fg
            Item {
                width: 27; height: 13; anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 24; height: 13; radius: 4; color: "transparent"; border.color: Qt.rgba(1, 1, 1, 0.55); border.width: 1.2
                    Rectangle { x: 2; y: 2; height: 9; radius: 2; width: Math.max(2, 20 * bar.batPct / 100)
                                color: bar.batPct <= 15 ? Theme.red : bar.filling ? Theme.green : Theme.fg } }
                Rectangle { x: 25; y: 4.5; width: 2; height: 4; radius: 1; color: Qt.rgba(1, 1, 1, 0.55) }
                Text { anchors.centerIn: parent; anchors.horizontalCenterOffset: -1; visible: bar.charging; text: bar.filling ? "\u{F140B}" : "\u{F06A5}"
                       font.family: Theme.sym; font.pixelSize: 11; color: "white"; style: Text.Outline; styleColor: Theme.bg }
            }
        }
        BarItem { bar: bar; menu: "wifi"; onHover: () => { if (bar.active !== "wifi") s.wifiNet_.refresh() } glyph: bar.wifiGlyph; glyphSize: 16; tint: bar.wifiBars < 0 ? Theme.dim : Theme.fg }
        BarItem {   // input source: boxed letters like macOS
            bar: bar; menu: "kb"
            Rectangle {
                width: kbt.implicitWidth + 8; height: 15; radius: 3; color: Theme.fg; anchors.verticalCenter: parent.verticalCenter
                Text { id: kbt; anchors.centerIn: parent; text: bar.kbText === "us" ? "US" : "AR"; color: Theme.bg
                       font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold }
            }
        }
        BarItem { bar: bar; glyph: "\u{F0349}"; glyphSize: 16; tip: "Spotlight"; onLeft: () => { if (bar.active === "cc") s.ccOpen = false; else bar.pop.visible = false; s.widgetsOpen = false; if (s.spotOpen) s.spotOpen = false; else { s.here(bar.screen); s.spotlight("") } } }
        BarItem {   // the two switches of macOS, and its green dot while a program uses the camera
            bar: bar; menu: "cc"
            Item {
                width: 16; height: 14; anchors.verticalCenter: parent.verticalCenter
                MiniSwitch { y: 0; lit: true }
                MiniSwitch { y: 7.6 }
            }
            Rectangle { visible: bar.camOn; width: 6; height: 6; radius: 3; color: Theme.green; anchors.verticalCenter: parent.verticalCenter }
        }
        BarItem {
            bar: bar; label: Qt.formatDateTime(clock.date, "ddd MMM d  h:mm AP")
            tip: Qt.formatDateTime(clock.date, "dddd d MMMM yyyy") + "\nClick: widgets"
            onLeft: () => { if (bar.active !== "") { if (bar.active === "cc") s.ccOpen = false; else bar.pop.visible = false } if (!s.widgetsOpen) s.here(bar.screen); s.widgetsOpen = !s.widgetsOpen }
        }
    }
    Connections { target: s; function onMenuRequestChanged() {
        if (s.menuRequest === "" || bar.screen !== s.screenNow) return;
        const it = bar.findItem(s.menuRequest); if (it) bar.toggleMenu(s.menuRequest, it) } }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Tip { id: tip; bar: bar }
    ControlCenter { bar: bar; s: bar.s; screen: bar.screen }
    Widgets { bar: bar; s: bar.s; screen: bar.screen }
    Osd { bar: bar; s: bar.s }
    Spotlight { bar: bar; s: bar.s; screen: bar.screen }
}
