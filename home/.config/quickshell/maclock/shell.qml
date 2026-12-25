import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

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
    property string batt: ""
    property bool charging: false
    property string layout: "us"
    property bool online: true
    property string fullName: Quickshell.env("USER") || ""
    property bool asked: false          // somebody is here: show the field
    property bool woke: false           // the screen was off until a moment ago
    signal wrong()

    function ask() { asked = true; rest.restart() }
    Timer { id: rest; interval: 15000; onTriggered: if (root.text === "" && !root.busy) root.asked = false; else restart() }
    function nextLayout() { Quickshell.execDetached(["pkill", "-USR1", "-x", "dwl"]) }
    function refresh() { clock.enabled = false; clock.enabled = true; bat.running = true }   // after sleep the minute timer is late

    // Nobody needs a lit lock screen: off after a minute, back with the first key or movement.
    IdleMonitor {
        timeout: 60; respectInhibitors: false
        onIsIdleChanged: {
            if (isIdle) { root.text = ""; root.asked = false }
            else { root.woke = true; wokeT.restart(); root.refresh() }
            Quickshell.execDetached([root.home + "/.local/bin/screen-power", isIdle ? "off" : "on"]);
        }
    }
    Timer { id: wokeT; interval: 300; onTriggered: root.woke = false }
    IpcHandler { target: "lock"; function refresh(): void { root.refresh() } }   // called by swayidle after sleep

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
    Process {   // both batteries together
        id: bat; running: true
        command: ["sh", "-c", "cat /sys/class/power_supply/BAT*/energy_now | paste -sd+ | bc; cat /sys/class/power_supply/BAT*/energy_full | paste -sd+ | bc; cat /sys/class/power_supply/AC/online; cat /sys/class/net/wl*/operstate; getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1"]
        stdout: StdioCollector { onStreamFinished: { const l = text.trim().split("\n"); if (+l[1] > 0) root.batt = Math.min(100, Math.round(l[0] / l[1] * 100)) + ""; root.charging = l[2] === "1"; root.online = l[3] === "up"; if (l[4]) root.fullName = l[4] } }
    }
    onNowChanged: bat.running = true    // once a minute, together with the clock
}
