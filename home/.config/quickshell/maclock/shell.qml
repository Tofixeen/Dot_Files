import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Quickshell.Services.Mpris
import Quickshell.Services.UPower

// Lock screen in the macOS style: wallpaper, large clock, battery, password.
// Started by scripts/lock.sh, which waits for "LOCKED" and starts swaylock if this program ends without
// "UNLOCKED". Until one of them has checked the password, dwl shows nothing else. Draws only when something changes.
ShellRoot {
    id: root
    readonly property string home: Quickshell.env("HOME")
    property string text: ""            // shared by all screens
    property string note: ""
    property bool busy: false
    property int fails: 0
    readonly property bool login: false // the login screen uses the same Face.qml
    // The bar's battery_status keeps the corrected level here (the gauge of BAT1 is wrong); upower if it is missing
    property string level: ""
    FileView { path: root.home + "/.local/state/macbar/battery"; watchChanges: true; printErrors: false
        onFileChanged: reload(); onLoaded: { const n = parseInt(text()); root.level = n >= 0 && n <= 100 ? n + "" : "" } }
    readonly property string batt: !UPower.displayDevice?.isLaptopBattery ? "" : level || Math.round(UPower.displayDevice.percentage * 100) + ""
    readonly property bool charging: !UPower.onBattery
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values.find(p => p.trackTitle) ?? null
    property string news: ""            // "2 new notifications · Discord"
    property string layout: "us"
    property bool online: true
    property string fullName: Quickshell.env("USER") || ""
    property bool asked: false          // somebody is here: show the field
    property bool woke: false           // the screen was off until a moment ago
    signal wrong()

    function ask() { asked = true; rest.restart() }
    Timer { id: rest; interval: 15000; onTriggered: if (root.text === "" && !root.busy) root.asked = false; else restart() }
    function nextLayout() { Quickshell.execDetached(["pkill", "-USR1", "-x", "dwl"]) }
    function refresh() { clock.enabled = false; clock.enabled = true; net.reload() }   // after sleep the minute timer is late

    // Nobody needs a lit lock screen: off after a minute, back with the first key or movement.
    IdleMonitor {
        timeout: 60; respectInhibitors: false
        onIsIdleChanged: {
            if (isIdle) root.dark(); else root.wake();
        }
    }
    // Screen off (idle, or Esc in the empty field) and on again. wake() is true when it was off.
    property bool isDark: false
    property real since: 0
    function dark() {
        if (isDark || woke) return;
        isDark = true; since = Date.now(); text = ""; asked = false;
        Quickshell.execDetached([home + "/.local/bin/screen-power", "off"]);
    }
    function wake(): bool {
        if (!isDark || Date.now() - since < 400) return false;   // the hand is still moving
        isDark = false; woke = true; wokeT.restart(); refresh();
        Quickshell.execDetached([home + "/.local/bin/screen-power", "on"]);
        return true;
    }
    function power(what) { if (what === "suspend") Quickshell.execDetached(["systemctl", "suspend"]) }   // locked: nothing else
    Timer { id: wokeT; interval: 300; onTriggered: root.woke = false }
    IpcHandler { target: "lock"; function refresh(): void { root.isDark = false; root.refresh() } }   // called by swayidle after sleep, the screen is on

    function enter() {
        if (busy || text === "") return;
        busy = true; note = "";
        if (!pam.start()) { busy = false; note = "Cannot check the password" }
    }
    PamContext {
        id: pam; config: "swaylock"     // the same rules as before
        onPamMessage: if (responseRequired) respond(root.text); else if (message) root.note = message
        onCompleted: r => {
            root.busy = false; root.text = "";
            if (r === PamResult.Success) { console.info("UNLOCKED"); lock.locked = false; bye.start(); return }
            root.fails++; if (root.note === "") root.note = "Wrong password"; root.wrong();
        }
        onError: e => { root.busy = false; root.text = ""; root.note = "Cannot check the password"; root.wrong() }
    }
    Timer { id: bye; interval: 150; onTriggered: Qt.quit() }   // let the unlock reach dwl first

    WlSessionLock {
        id: lock; locked: true
        onSecureChanged: if (secure) console.info("LOCKED")
        WlSessionLockSurface { id: sf; color: "#1c1c1e"; Face { anchors.fill: parent; r: root; bigWall: "file://" + wallF.text().trim(); wall: smallF.text() !== "" && smallF.text().startsWith(wallF.text().trim() + " ") ? "file://" + root.home + "/.cache/lockwall.jpg" : bigWall } }
    }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    property alias now: clock.date
    FileView { id: smallF; path: root.home + "/.cache/lockwall.src"; blockLoading: true; printErrors: false }
    FileView { id: wallF; path: root.home + "/.cache/current_wallpaper"; blockLoading: true }
    FileView { path: root.home + "/.cache/current_kb_layout"; watchChanges: true; printErrors: false
        onFileChanged: reload(); onLoaded: root.layout = text().trim() || "us" }
    FileView { id: net; path: "/sys/class/net/wlan0/operstate"; printErrors: false; onLoaded: root.online = text().trim() === "up" }
    onNowChanged: net.reload()          // once a minute, together with the clock
    Process { running: true; command: ["sh", "-c", "getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1"]
        stdout: StdioCollector { onStreamFinished: if (text.trim()) root.fullName = text.trim() } }
    // The bar keeps the list of open notifications here; only those that came after locking count
    property var before: null
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/macbar-notes.json"; watchChanges: true; printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let l = []; try { l = JSON.parse(text()) } catch (e) { return }
            if (!root.before) root.before = l.map(n => n[0]);
            const fresh = l.filter(n => !root.before.includes(n[0]));
            const apps = [...new Set(fresh.map(n => n[1]).filter(a => a))].slice(-3).join(", ");
            root.news = !fresh.length ? "" : fresh.length + (fresh.length > 1 ? " new notifications" : " new notification") + (apps ? " \u00b7 " + apps : "");
        }
        onLoadFailed: root.before = []
    }
}
