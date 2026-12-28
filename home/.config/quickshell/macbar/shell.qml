//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.Polkit
import Quickshell.Services.SystemTray

// macOS Tahoe style menu bar for dwl (after MacShell's MacBar), replacing waybar.
ShellRoot {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property string sc: home + "/.local/bin/"
    // terminal for the tools that bar and widgets open: floats, 10 % smaller than the scratchpad (120x34). dwl floats every
    // window with "barpop" in its name; exactly "barpop" is the calendar, which has no title bar
    readonly property string toolTerm: "st -n barpopterm -g 108x31 "
    readonly property string st: sc + "status/"
    property alias dwl_: dwl
    property alias cpu_: cpu
    property alias temp_: temp
    property alias ram_: ram
    property alias gpu_: gpu
    property alias rec_: rec
    property alias mic_: mic
    property alias bat_: bat
    property alias wifi_: wifi
    property alias bt_: bt
    property alias vol_: vol
    property alias light_: light
    property alias kb_: kb
    property string menuRequest: ""
    // Desktop Switches (penguin menu, or `deskswitch` in a terminal); dwl reads the same file
    property bool missionOn: true
    property bool gesturesOn: true
    property bool dockOn: true
    FileView { id: swF; path: Quickshell.env("HOME") + "/.config/deskswitches"; watchChanges: true; printErrors: false; blockLoading: true
        onFileChanged: reload()
        onLoaded: { const t = text(), on = n => !new RegExp("^" + n + " 0$", "m").test(t); missionOn = on("mission"); gesturesOn = on("gestures"); dockOn = on("dock") } }
    function deskSwitch(name, on) {
        if (name === "mission") missionOn = on; else if (name === "gestures") gesturesOn = on; else dockOn = on;
        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/deskswitch", name, on ? "on" : "off"]); swT.restart() }
    Timer { id: swT; interval: 600; onTriggered: swF.reload() }   // the first time there was no file to watch
    property bool barVisible: true
    property bool ccOpen: false
    property bool widgetsOpen: false   // clock: Notification Center widgets
    property bool spotOpen: false
    property bool appsOpen: false      // the Apps panel of the Dock
    property alias dock_: dock
    property alias notes_: notes
    property alias wifiNet_: wifiNet
    property alias auth_: auth
    // How bright is the screen behind the next panel? Asked when the pointer comes near, so the answer is there before the click.
    readonly property bool panelOpen: ccOpen || widgetsOpen || spotOpen || appsOpen || menuOpen || auth.visible || powerAsk.visible
    property bool menuOpen: false
    // Screen for the Dock, Spotlight and everything that opens with a key: the active one of dwl. It stays while a
    // panel is open. here() = opened by a click on the bar of that screen.
    property string outName: ""
    readonly property var screenNow: Quickshell.screens.find(d => d.name === outName && d.width > 0) ?? Quickshell.screens.find(d => d.name !== "" && d.width > 0) ?? Quickshell.screens[0] ?? null
    function follow() { if (!panelOpen && dwl.active !== "") outName = dwl.active }
    function here(d) { if (d && d.name) outName = d.name }
    onPanelOpenChanged: follow()
    Connections { target: dwl; function onActiveChanged() { root.follow() } }
    Binding { target: Theme; property: "sw"; value: root.screenNow?.width ?? 1920 }
    Binding { target: Theme; property: "sh"; value: root.screenNow?.height ?? 1080 }
    Binding { target: Theme; property: "held"; value: root.panelOpen }
    property real lookedAt: 0
    function look() { const t = Date.now(); if (panelOpen || t - lookedAt < 250) return; lookedAt = t; dwl.send("look") }
    Timer { running: true; interval: 800; onTriggered: root.look() }
    // opened with a key: measure first, then open
    function after(f) { if (panelOpen) { f(); return } look(); soon.f = f; soon.restart() }
    Timer { id: soon; property var f: null; interval: 45; onTriggered: { const g = f; f = null; if (g) g() } }
    onAppsOpenChanged: if (appsOpen) { ccOpen = widgetsOpen = spotOpen = false }
    onSpotOpenChanged: if (spotOpen) appsOpen = false
    onWidgetsOpenChanged: if (widgetsOpen) appsOpen = false
    onCcOpenChanged: if (ccOpen) appsOpen = false
    property string spotMode: ""       // "" (everything), apps, files, actions, clip, emoji
    readonly property string stateDir: home + "/.local/state/macbar/"
    Process { running: true; command: ["mkdir", "-p", root.stateDir] }
    function spotlight(mode) { if (mode === "apps") { after(() => appsOpen = true); return } if (spotOpen) openSpot(mode); else after(() => openSpot(mode)) }
    function openSpot(mode) { spotMode = mode; spotOpen = true }
    // "" = ask what to do, or "Restart", "Shut Down", "Log Out" = ask if that is really wanted
    function askPower(what) { ccOpen = widgetsOpen = spotOpen = appsOpen = false; after(() => powerAsk.ask(what)) }
    function run(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }

    // --- data (all event-driven or slow intervals, like the old waybar config) ---
    Dwl { id: dwl }
    StatusSource { id: cpu; command: [root.st + "cpu_usage"]; interval: 10 }
    StatusSource { id: temp; command: [root.st + "cpu_temp.sh"]; interval: 10 }
    StatusSource { id: ram; command: [root.st + "ram_usage"]; interval: 10 }
    StatusSource { id: gpu; command: [root.st + "gpu_usage"]; interval: 10 }
    StatusSource { id: rec; command: [root.st + "rec_status.sh"] }
    StatusSource { id: mic; command: [root.st + "mic_wave.sh"] }
    StatusSource { id: bat; command: [root.st + "battery_status"]; interval: 15 }
    StatusSource { id: wifi; command: [root.st + "wifi_status.sh"]; interval: 30 }
    StatusSource { id: bt; command: [root.st + "bluetooth_status.sh"] }
    StatusSource { id: vol; command: [root.st + "volume_status.sh"] }   // rich tooltip only
    StatusSource {
        id: light; interval: 15
        command: ["sh", "-c", "read b < /sys/class/backlight/intel_backlight/brightness; read m < /sys/class/backlight/intel_backlight/max_brightness; echo $((b*100/m))"]
    }
    FileView {   // dwl rewrites this file on every layout switch
        id: kb; path: root.home + "/.cache/current_kb_layout"
        watchChanges: true; onFileChanged: reload()
    }
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    readonly property var sink: Pipewire.defaultAudioSink?.audio ?? null
    readonly property int volPct: sink ? Math.round(sink.volume * 100) : 0
    readonly property bool volMuted: sink ? sink.muted : false
    function setVol(p) { if (sink) { sink.muted = false; sink.volume = Math.max(0, Math.min(1, p / 100)) } }
    function setLight(p) {
        p = Math.max(1, Math.min(100, Math.round(p)));
        light.text = String(p);
        run("brightnessctl -q set " + p + "%");
    }

    // --- switches shared by the menus, Control Center and Spotlight ---
    // iwd needs a moment, so the new state is shown at once and read back afterwards
    readonly property bool wifiOn: wifi.cls !== "disabled"
    function setWifi(on) {
        run("iwctl device wlan0 set-property Powered " + (on ? "on" : "off"));
        wifi.cls = on ? "disconnected" : "disabled"; wifi.text = on ? "Offline" : "Off"; wifi.tip = "";
        wifiAgain.tries = 0; wifiAgain.restart();
    }
    Timer { id: wifiAgain; interval: 2500; property int tries: 0   // joining a network can take some seconds
        onTriggered: { wifi.refresh(); if (++tries < 4 && wifi.cls === "disconnected") restart() } }
    readonly property bool btOn: bt.cls !== "off"
    readonly property bool btBusy: btCtl.running
    function setBt(on) { if (btCtl.running) return; btCtl.command = [sc + "bluetooth-ctl.sh", on ? "on" : "off"]; btCtl.running = true }
    Process { id: btCtl; onExited: code => { if (code !== 0) root.run("notify-send -a Bluetooth 'Bluetooth' 'Could not switch Bluetooth " + btCtl.command[1] + "'") } }
    readonly property bool airplane: !wifiOn && !btOn
    property bool btBefore: false      // Bluetooth comes back after airplane mode only if it was on
    function setAirplane(on) {
        if (on) { btBefore = btOn; if (btOn) setBt(false); setWifi(false) }
        else { setWifi(true); if (btBefore) setBt(true); btBefore = false }
    }
    // Night Shift: dwl makes the screen warmer (scripts/nightshift); the file holds the temperature, 0 = off
    readonly property bool nightOn: parseInt(nightF.text()) > 0
    FileView { id: nightF; path: root.home + "/.cache/nightshift"; watchChanges: true; printErrors: false; onFileChanged: reload() }
    function setNight(on) { run(sc + "nightshift " + (on ? "on" : "off")) }

    // Focus: notifications go to the Notification Center without a banner, urgent ones still show
    property bool focusOn: false
    property double focusUntil: 0      // 0 = until it is turned off
    function setFocus(on) { focusOn = on; focusUntil = 0; saveFocus() }
    function focusFor(min) { focusOn = true; focusUntil = Date.now() + min * 60000; saveFocus() }
    function saveFocus() { focusF.setText(focusOn ? String(focusUntil) : "off"); focusT.arm() }
    FileView { id: focusF; path: root.stateDir + "focus"; printErrors: false; blockLoading: true   // survives a reload of the bar
        onLoaded: { const t = text().trim(); if (t === "" || t === "off") return; const u = +t || 0; if (u > 0 && u <= Date.now()) return; root.focusUntil = u; root.focusOn = true; focusT.arm() } }
    Timer { id: focusT   // looks again after sleep: a timer stands still while the laptop sleeps
        function arm() { stop(); if (root.focusOn && root.focusUntil > 0) { interval = Math.max(500, Math.min(600000, root.focusUntil - Date.now())); start() } }
        onTriggered: if (Date.now() >= root.focusUntil) root.setFocus(false); else arm() }

    // Super+B (via scripts/bar-toggle) and anything else: qs -c macbar ipc call bar toggle
    IpcHandler {
        target: "bar"
        function toggle(): void { root.barVisible = !root.barVisible }
        function refresh(): void { Quickshell.reload(false) }   // Ctrl+Alt+R (session/refresh); keeps the notifications
        function cc(): void { if (root.ccOpen) root.ccOpen = false; else root.after(() => root.ccOpen = true) }
        function widgets(): void { if (root.widgetsOpen) root.widgetsOpen = false; else root.after(() => root.widgetsOpen = true) }
        function apps(): void { if (root.appsOpen) root.appsOpen = false; else root.after(() => root.appsOpen = true) }
        function peek(name: string): void { (docks.find(d => d.screen && d.screen.name === outName) ?? dock).peekAt(name) }
        function wifi(ssid: string): void { const n = wifiNet.nets.find(x => x.ssid === ssid); if (n) wifiNet.join(n) }
        function spotlight(mode: string): void {
            if (mode === "apps") { if (root.appsOpen) root.appsOpen = false; else root.spotlight(mode); return }
            const m = ["files", "actions", "clip", "emoji"].includes(mode) ? mode : "";
            if (root.spotOpen && root.spotMode === m) root.spotOpen = false; else root.spotlight(m) }
        function power(): void { root.askPower("") }   // power button held
        function menu(name: string): void { root.after(() => { root.menuRequest = name; root.menuRequest = "" }) }
    }

    Variants {
        model: Quickshell.screens
        Bar { required property var modelData; screen: modelData; shell: root }
    }
    Dock { id: dock; shell: root }   // on the active screen; with hiding off it stays, and the other screens get their own
    Variants {
        id: moreDocks
        model: dock.hiding || !dock.display ? [] : Quickshell.screens.filter(d => d !== dock.display && d.name !== "" && d.width > 0)
        Dock { required property var modelData; fixed: modelData; shell: root }
    }
    readonly property var docks: [dock].concat(moreDocks.instances)
    Notifications { id: notes; s: root }
    AuthDialog { id: auth; screen: root.screenNow }
    PowerDialog { id: powerAsk; screen: root.screenNow; shell: root }
    Wifi { id: wifiNet; dialog: auth; s: root }
    PolkitAgent {   // programs that need the administrator password ask here
        id: polkit
        onAuthenticationRequestStarted: root.after(askPolkit)
        function askPolkit() {
            const f = flow; if (!f) return;
            auth.ask({ icon: "\u{F033E}", title: f.message, text: "Enter the password of " + (f.selectedIdentity?.displayName || f.selectedIdentity?.name || "the administrator") + " to allow this.", ok: "Allow", doing: "Checking",
                fields: [{ name: "Password", secret: true, min: 1 }], accept: v => f.submit(v[0]), cancel: () => f.cancelAuthenticationRequest() });
        }
    }
    Connections { target: polkit.flow; ignoreUnknownSignals: true
        function onAuthenticationFailed() { auth.fail("That password is not correct. Try again.") }
        function onAuthenticationSucceeded() { auth.done() }
        function onAuthenticationRequestCancelled() { auth.done() } }
}

