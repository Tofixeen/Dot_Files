import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray

// macOS menu bar for dwl. Left: system menu, app menu, Window/View/Go menus, Draw (Inkpane).
// Right: menu extras (each opens a macOS style menu), Control Center, clock.
PanelWindow {
    id: bar
    property var shell
    readonly property var s: shell
    readonly property var dwl: s.dwl_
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
    function term(title, cmd) { s.run("setsid -f st -T '" + title + "' -e bash -c \"" + cmd + "; echo; read -rsn1 -p 'press any key to close'\"") }
    function appName(a) {
        const names = { "st-256color": "Terminal", "st": "Terminal", "org.pwmt.zathura": "Zathura", "org.gnome.Nautilus": "Files" };
        if (!a) return "Finder";
        if (names[a]) return names[a];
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
    readonly property string recLabel: !/camera/.test(s.rec_.cls) ? "REC" : /recording/.test(s.rec_.cls) ? "REC + CAM" : "CAM"
    readonly property string kbText: (s.kb_.text() || "us").trim()
    Binding { target: Theme; property: "sw"; value: bar.screen.width }
    Binding { target: Theme; property: "sh"; value: bar.screen.height }
    readonly property int curTag: { for (let i = 0; i < dwl.tags.length; i++) if (dwl.tags[i].s === 1) return i; return 0 }

    // ---------- menus ----------
    property string active: ""
    property string confirm: ""          // "Shut Down" etc. waits for a second click
    onActiveChanged: s.menuOpen = active !== "" && active !== "cc"
    property var btData: ({ on: s.bt_.cls !== "off", devices: [] })
    property var recent: []              // recently used files (~/.local/share/recently-used.xbel)
    property var procs: []               // for Force Quit
    property int updates: -1             // pending package updates, -1 = not checked
    property double updAt: 0
    Process { id: recentProc
        command: ["sh", "-c", "grep -o 'href=\"file://[^\"]*\"' \"$HOME/.local/share/recently-used.xbel\" 2>/dev/null | sed 's/^href=\"file:\\/\\///; s/\"$//' | tac | awk '!seen[$0]++' | head -12"]
        stdout: StdioCollector { onStreamFinished: bar.recent = text.split("\n").filter(l => l).map(l => { try { return decodeURIComponent(l) } catch (e) { return l } }) } }
    Process { id: procsProc
        command: ["sh", "-c", "ps -u \"$USER\" -o pid=,rss=,comm= --sort=-rss | awk '$2 > 20000 && $3 !~ /^(dwl|Xwayland|qs|quickshell|pipewire|wireplumber|pipewire-pulse|systemd|dbus-.*|sh|bash|zsh)$/' | head -10"]
        stdout: StdioCollector { onStreamFinished: bar.procs = text.split("\n").filter(l => l.trim()).map(l => { const f = l.trim().split(/\s+/); return { pid: f[0], mb: Math.round(f[1] / 1024), name: f.slice(2).join(" ") } }) } }
    Process { id: updProc
        command: ["sh", "-c", "checkupdates 2>/dev/null | wc -l"]
        stdout: StdioCollector { onStreamFinished: { bar.updates = parseInt(text) || 0; bar.updAt = Date.now() } } }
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
        for (const f of recent) a.push({ text: base(f), action: () => openFile(f) });
        a.push({ sep: true }, { text: "Clear Menu", action: () => { s.run("rm -f \"$HOME/.local/share/recently-used.xbel\""); recent = [] } });
        return a;
    }
    // every item of the menu bar, for the Help search
    function allItems() {
        const out = [], seen = {};
        const titles = { system: "System", app: appName(dwl.appid), file: "File", edit: "Edit", format: "Format", view: "View", go: "Go", window: "Window" };
        const walk = (list, path) => { for (const d of list) {
            if (d.sub) walk(d.sub, path + " ▸ " + d.text);
            else if (d.text && d.action && !d.disabled && !seen[path + d.text]) { seen[path + d.text] = 1; out.push({ d: d, path: path }) } } };
        for (const n in titles) walk(items(n), titles[n]);
        return out;
    }
    function openMenu(name, item) { openMenuAt(name, item.mapToItem(null, 0, 0).x) }
    function openMenuAt(name, x) {
        hideTip(); s.spotOpen = false;
        if (name === "cc") { s.widgetsOpen = false; switching = true; pop.visible = false; switching = false; active = "cc"; s.ccOpen = true; return }
        if (s.ccOpen) { ccSwitch = true; s.ccOpen = false; ccSwitch = false }
        confirm = "";
        // two menu windows take turns: the old one fades out where it is while the new one drops down
        const old = pop.visible ? pop : null;
        if (old) pop = old === menuA ? menuB : menuA;
        pop.name = name; active = name;
        bar.pop.search = name === "help";
        bar.pop.menuWidth = name === "help" || name === "temp" ? 300 : ["power", "wifi", "battery", "rec"].includes(name) ? 290 : 240;
        bar.pop.wantX = x - 4;
        if (name === "wifi") { s.wifiNet_.refresh(); s.wifiNet_.scan() }
        if (name === "bt") btProc.running = true;
        if (["power", "battery", "system"].includes(name)) pwProc.running = true;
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
    readonly property var order: ["system", "app", "file", "edit", "format", "view", "go", "window", "help", "inkpane", "cpu", "temp", "ram", "gpu", "rec", "mic", "kb", "sound", "bt", "battery", "wifi", "cc"]
    function stepMenu(dir) {   // Left/Right arrows walk the menu titles, like macOS
        let i = order.indexOf(active);
        for (let k = 0; k < order.length; k++) {
            i = (i + dir + order.length) % order.length;
            const it = findItem(order[i]);
            if (it && it.visible) { openMenu(order[i], it); return }
        }
    }
    function toggleMenu(name, item) { if (active === name) { if (name === "cc") s.ccOpen = false; else bar.pop.visible = false } else openMenu(name, item) }
    function ask(what, act) { return { text: confirm === what ? "Click again to " + what : what + "…", danger: confirm === what, keep: confirm !== what,
                                       action: () => { if (bar.pop.fresh()) return; if (confirm === what) act(); else confirm = what } } }

    function items(name) {
        const S = s, D = dwl;
        switch (name) {
        case "system": return [
            { text: "About This Computer", action: () => term("About", "fastfetch") },
            { sep: true },
            { text: "System Settings…", action: () => openMenuAt("cc") },
            { text: "Spotlight Search…", right: "⌘Space", action: () => S.spotlight("") },
            { text: "Software Update…", right: updates > 0 ? updates + (updates > 1 ? " updates" : " update") : "",
              action: () => term("Software Update", "doas pacman -Syu") },
            { sep: true },
            { text: "Recent Items", sub: recentItems() },
            { sep: true },
            { text: "Force Quit…", right: "⌥⇧C", sub: procs.length ? [{ header: "Click twice to force quit" }].concat(procs.map(p => ({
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
                { text: "Edit TLP Config", action: () => S.run("setsid -f st -T 'edit tlp' -e sudoedit /etc/tlp.d/01-power.conf") },
                { text: "Edit Throttled Config", action: () => S.run("setsid -f st -T 'edit throttled' -e sudoedit /etc/throttled.conf") },
                { text: "View rapl-cap Script", action: () => term("rapl-cap script", "less /usr/local/bin/rapl-cap") } ] },
            { sep: true },
            { text: "Sleep", action: () => S.run("systemctl suspend") },
            { text: "Hibernate", disabled: !pw.hibernate, right: pw.hibernate ? "" : "needs disk swap", action: () => S.run("systemctl hibernate") },
            ask("Restart", () => S.run("systemctl reboot")),
            ask("Shut Down", () => S.run("systemctl poweroff")),
            { sep: true },
            { text: "Lock Screen", right: "", action: () => S.run(S.sc + "lock.sh") },
            ask("Log Out", () => S.run("pkill -x dwl")),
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
                { text: "Hide " + n, right: "⌥N", disabled: !has, action: () => key(["alt"], "n") },
                { text: "Show Hidden Window", right: "⌥⇧N", action: () => key(["alt", "shift"], "n") },
                { sep: true },
                { text: "Quit " + n, right: "⌥⇧C", disabled: !has, action: () => key(["alt", "shift"], "c") },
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
            for (const h of hits) a.push({ text: h.d.text, right: h.path, action: h.d.action });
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
                { text: "Mission Control", right: "⌘↑", action: () => key(["logo"], "Up") },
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
            return a;
        }
        case "view": return [
            { header: "Layout" },
            { text: "Tile", glyph: "\u{F0570}", check: D.symbol.startsWith("[]="), action: () => D.send("layout []=") },
            { text: "Floating", glyph: "\u{F05AF}", check: D.symbol.startsWith("><>"), action: () => D.send("layout ><>") },
            { text: "Monocle", glyph: "\u{F0293}", check: D.symbol.startsWith("[M]"), action: () => D.send("layout [M]") },
            { text: "Spiral", glyph: "\u{F0574}", check: D.symbol.startsWith("[@]"), action: () => D.send("layout [@]") },
            { text: "Dwindle", glyph: "\u{F0E6B}", check: D.symbol.startsWith("[\\]"), action: () => D.send("layout [\\]") },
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
                         check: t.s === 1, right: "⌥" + (i + 1), action: () => D.view(i) });
            }
            a.push({ sep: true }, { text: "Show All Desktops", right: "⌥0", action: () => D.send("view " + ((1 << D.tags.length) - 1)) });
            return a;
        }
        case "cpu": return [
            { header: "CPU   " + S.cpu_.text }, { info: Theme.pango(S.cpu_.tip), mono: true },
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run("st -e btop") } ];
        case "temp": return [
            { header: "Temperature   " + S.temp_.text }, { info: Theme.pango(S.temp_.tip) },
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run("st -e btop") } ];
        case "ram": return [
            { header: "Memory   " + S.ram_.text }, { info: Theme.pango(S.ram_.tip) },
            { sep: true }, { text: "Open Activity Monitor (btop)", action: () => S.run("st -e btop") } ];
        case "gpu": return [
            { header: "GPU   " + S.gpu_.text }, { info: Theme.pango(S.gpu_.tip) },
            { sep: true }, { text: "Open GPU Monitor (intel_gpu_top)", action: () => S.run("st -e $HOME/.local/bin/gpu-monitor") } ];
        case "stats": return [
            { header: "Activity" },
            { text: "CPU", glyph: "\u{F0EE0}", right: S.cpu_.text, disabled: false, action: () => S.run("st -e btop") },
            { text: "Temperature", glyph: "\u{F050F}", right: S.temp_.text, action: () => S.run("st -e btop") },
            { text: "Memory", glyph: "\u{F035B}", right: S.ram_.text, action: () => S.run("st -e btop") },
            { text: "GPU", glyph: "\u{F08AE}", right: S.gpu_.text, action: () => S.run("st -e btop") },
            { sep: true },
            { info: Theme.pango(S.cpu_.tip), mono: true },
            { sep: true },
            { info: Theme.pango(S.temp_.tip) },
            { sep: true },
            { text: "Open Activity Monitor (btop)", action: () => S.run("st -e btop") },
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
            { switchRow: recLabel === "CAM" ? "Camera in Use" : recOn ? "Recording" : "Not Recording", title: true },
            { sep: true }, { header: "Screen · Mic · Camera" },
            { info: Theme.pango(S.rec_.tip) },
            { sep: true }, { header: "Screenshot" },
            { text: "Capture Selection", glyph: "\u{F0489}", action: () => S.run(S.sc + "shot-area") },
            { text: "Capture Window", glyph: "\u{F05AF}", action: () => S.run("sleep .4; " + S.sc + "shot-window") },
            { text: "Capture Entire Screen", glyph: "\u{F0379}", action: () => S.run("sleep .4; " + S.sc + "shot-full") },
        ];
        case "mic": return [
            { switchRow: micOn ? "Microphone in Use" : "Microphone Idle", title: true },
            { sep: true },
            { info: Theme.pango(S.mic_.tip) },
            { sep: true },
            { text: "Input Settings…", action: () => S.run("pavucontrol -t 4") },
        ];
        case "display": return [
            { switchRow: "Display", title: true },
            { slider: +S.light_.text || 0, glyph: "\u{F00DF}", move: v => S.setLight(v) },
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
                { slider: S.volMuted ? 0 : S.volPct, glyph: volGlyph, move: v => S.setVol(Math.round(v)) },
                { sep: true }, { header: "Output" },
            ];
            const def = Pipewire.defaultAudioSink;
            for (const n of Pipewire.nodes.values)
                if (n.isSink && !n.isStream && n.audio)
                    a.push({ text: n.description || n.nickname || n.name, check: def && n.id === def.id,
                             action: () => Pipewire.preferredDefaultAudioSink = n });
            a.push({ sep: true }, { info: Theme.pango((S.vol_.tip.split("\n").find(l => l.startsWith("Playing")) || "")) },
                   { sep: true }, { text: "Sound Settings…", action: () => S.run("pavucontrol") });
            return a;
        }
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
                    { text: "Powertop", action: () => S.run("st -e doas powertop") } ] },
                { sep: true },
                { text: "Lock Screen", action: () => S.run(S.sc + "lock.sh") },
                { text: "Sleep", action: () => S.run("systemctl suspend") },
                { text: "Hibernate", disabled: !pw.hibernate, right: pw.hibernate ? "" : "needs disk swap", action: () => S.run("systemctl hibernate") },
                { sep: true },
                ask("Restart", () => S.run("systemctl reboot")),
                ask("Shut Down", () => S.run("systemctl poweroff")),
                ask("Log Out", () => S.run("pkill -x dwl")),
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
                a.push(m ? { text: m[2] + " (" + m[1] + ")", right: m[3] + "  ·  " + m[4] } : { info: l });
            }
            a.push({ sep: true },
                   { text: "Open Powertop Monitor", action: () => S.run("st -e doas powertop") },
                   { text: "Power Status (TLP)", action: () => term("TLP status", "doas tlp-stat -s -b -p | less -R") },
                   { sep: true },
                   { text: "Sleep", action: () => S.run("systemctl suspend") },
                   { text: "Hibernate", disabled: !pw.hibernate, right: pw.hibernate ? "" : "needs disk swap", action: () => S.run("systemctl hibernate") },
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
            const bc = (cmd, d) => { S.run(mb + "bt-connect.sh " + cmd + " '" + d.mac + "' '" + d.name.replace(/'/g, "") + "'"); btLater.restart() };
            if (btData.on) {
                const mine = btData.devices.filter(d => d.paired), near = btData.devices.filter(d => !d.paired);
                const row = d => ({ text: d.name, glyph: d.connected ? "\u{F00B1}" : "\u{F00AF}", check: d.connected, right: d.connected ? "Connected" : "",
                                    action: () => bc(d.connected ? "disconnect" : "connect", d) });
                a.push({ sep: true }, { header: "My Devices" });
                if (!mine.length) a.push({ info: "No paired devices" });
                a.push(...mine.map(row));
                if (near.length) a.push({ sep: true }, { header: "Nearby Devices" }, ...near.slice(0, 8).map(row));
                a.push({ sep: true }, { text: btScanning ? "Scanning…" : "Scan for Devices", keep: true, disabled: btScanning,
                                        action: () => { btScanning = true; S.run(mb + "bt-connect.sh scan"); btScanT.restart() } });
                if (mine.length) a.push({ text: "Forget Device", sub: mine.map(d => ({ text: d.name, action: () => bc("forget", d) })) });
            }
            a.push({ sep: true }, { text: "Bluetooth in Terminal…", action: () => S.run("setsid -f $HOME/.local/bin/bt-tui") });
            return a;
        }
        case "wifi": {
            const N = S.wifiNet_, a = [{ switchRow: "Wi‑Fi", on: S.wifiOn, action: () => { S.setWifi(!S.wifiOn); N.soon() } }];
            if (!S.wifiOn) return a;
            const row = n => ({ text: n.ssid, glyph: ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"][Math.min(4, n.bars)],
                                right: n.sec === "open" ? "" : "\u{F033E}", check: n.on, bold: n.on, action: () => N.join(n) });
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
        : "Longer battery life, slower computer: half the CPU threads (4 of 8), a lower CPU limit (1.4 GHz) and slower graphics."
    function refreshPower() { pwProc.running = true }
    Process { id: pwProc; command: [bar.mb + "power-state.sh"]
        stdout: StdioCollector { onStreamFinished: { try { bar.pw = JSON.parse(text) } catch (e) {} } } }
    Timer { id: pwLater; interval: 3500; onTriggered: pwProc.running = true }   // rapl-cap waits 2 s for TLP
    function setSaver(on) { s.run("doas sh -c '" + (on ? "touch" : "rm -f") + " /run/power-saver; /usr/local/bin/rapl-cap'"); 
        pw = Object.assign({}, pw, { saver: on, mode: pw.mode === "ac" ? "ac" : on ? "saver" : "battery" }); pwLater.restart() }
    property bool btScanning: false
    Timer { id: btScanT; interval: 6500; onTriggered: { bar.btScanning = false; btProc.running = true } }
    Timer { id: btLater; interval: 2500; onTriggered: { btProc.running = true; s.bt_.refresh() } }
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
        BarItem { bar: bar; menu: "format"; label: "Format" }
        BarItem { bar: bar; menu: "view"; label: "View" }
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
        // recording: always shown. Grey ring = not recording; red pill = something records the screen (REC), uses the camera (CAM), or both
        BarItem {
            bar: bar; menu: "rec"
            Item {
                visible: !bar.recOn; width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.fill: parent; radius: 7; color: "transparent"; border.color: Theme.dim; border.width: 1.5 }
                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: Theme.dim }
            }
            Rectangle {
                visible: bar.recOn; width: recRow.implicitWidth + 12; height: 17; radius: 8.5
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient { GradientStop { position: 0; color: Qt.lighter(Theme.red, 1.15) } GradientStop { position: 1; color: Theme.red } }
                Row { id: recRow; anchors.centerIn: parent; spacing: 4
                    Rectangle { width: 7; height: 7; radius: 3.5; color: "white"; anchors.verticalCenter: parent.verticalCenter
                        // same 1.6 s pulse in 20 steps a second: a third of the GPU and CPU of a 60 fps animation
                        property int step: 0
                        opacity: 1 - 0.75 * (step < 16 ? step : 32 - step) / 16
                        Timer { interval: 50; repeat: true; running: bar.recOn; onTriggered: parent.step = (parent.step + 1) % 32 } }
                    Text { text: bar.recLabel; color: "white"; font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold }
                }
            }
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
        BarItem {   // input source: boxed letters like macOS
            bar: bar; menu: "kb"
            Rectangle {
                width: kbt.implicitWidth + 8; height: 15; radius: 3; color: Theme.fg; anchors.verticalCenter: parent.verticalCenter
                Text { id: kbt; anchors.centerIn: parent; text: bar.kbText === "us" ? "US" : "AR"; color: Theme.bg
                       font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold }
            }
        }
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
                return "<b>" + (bar.charging ? "Charging" : "On battery") + "  ·  " + w + " now</b>\n" + bats
                       + "\n" + (left[1] ? (bar.charging ? "Full in " : "Time left: ") + left[1] : t.split("\n")[0]);
            }
            tint: s.bat_.cls === "critical" ? Theme.red : Theme.fg
            Item {
                width: 27; height: 13; anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 24; height: 13; radius: 4; color: "transparent"; border.color: Qt.rgba(1, 1, 1, 0.55); border.width: 1.2
                    Rectangle { x: 2; y: 2; height: 9; radius: 2; width: Math.max(2, 20 * bar.batPct / 100)
                                color: bar.batPct <= 15 ? Theme.red : bar.charging ? Theme.green : Theme.fg } }
                Rectangle { x: 25; y: 4.5; width: 2; height: 4; radius: 1; color: Qt.rgba(1, 1, 1, 0.55) }
                Text { anchors.centerIn: parent; anchors.horizontalCenterOffset: -1; visible: bar.charging; text: "\u{F140B}"
                       font.family: Theme.sym; font.pixelSize: 11; color: "white"; style: Text.Outline; styleColor: Theme.bg }
            }
        }
        BarItem { bar: bar; menu: "wifi"; onHover: () => { if (bar.active !== "wifi") s.wifiNet_.refresh() } glyph: bar.wifiGlyph; glyphSize: 16; tint: bar.wifiBars < 0 ? Theme.dim : Theme.fg }
        BarItem { bar: bar; visible: s.focusOn; glyph: "\u{F0594}"; glyphSize: 14; tip: "Focus is on: notifications are hidden\nClick to turn it off"; onLeft: () => s.setFocus(false) }
        BarItem { bar: bar; glyph: "\u{F0349}"; glyphSize: 16; tip: "Spotlight"; onLeft: () => { if (bar.active === "cc") s.ccOpen = false; else bar.pop.visible = false; s.widgetsOpen = false; if (s.spotOpen) s.spotOpen = false; else s.spotlight("") } }
        BarItem { bar: bar; menu: "cc"; glyph: "\u{F0521}"; glyphSize: 17 }
        BarItem {
            bar: bar; label: Qt.formatDateTime(clock.date, "ddd MMM d  h:mm AP")
            tip: Qt.formatDateTime(clock.date, "dddd d MMMM yyyy") + "\nClick: widgets"
            onLeft: () => { if (bar.active !== "") { if (bar.active === "cc") s.ccOpen = false; else bar.pop.visible = false } s.widgetsOpen = !s.widgetsOpen }
        }
    }
    Connections { target: s; function onMenuRequestChanged() {
        if (s.menuRequest === "") return;
        const it = bar.findItem(s.menuRequest); if (it) bar.toggleMenu(s.menuRequest, it) } }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Tip { id: tip; bar: bar }
    ControlCenter { bar: bar; s: bar.s; screen: bar.screen }
    Widgets { bar: bar; s: bar.s; screen: bar.screen }
    Osd { bar: bar; s: bar.s }
    Spotlight { bar: bar; s: bar.s; screen: bar.screen }
}
