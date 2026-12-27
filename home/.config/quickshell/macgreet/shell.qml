import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import Quickshell.Services.UPower

// Login screen on tty1, the twin of the lock screen (same Face.qml). greetd checks the password and starts the
// session; this program only shows and asks. It runs as the user "greeter", inside cage, and is gone after login.
// The real copy is /etc/greetd/macgreet (owned by root): edit ~/.config/quickshell/macgreet or maclock, then
// run "login-screen install".
ShellRoot {
    id: root
    readonly property bool login: true
    readonly property string home: "/nonexistent"      // no ~/.face from here, see `picture`
    readonly property string wall: "file://" + (Quickshell.env("MACGREET_WALL") || "/var/lib/macgreet/wall.jpg")
    property string user: ""
    property string fullName: " "
    property string text: ""
    property string note: ""
    property bool busy: false
    property bool asked: false
    property bool woke: false
    property bool leaving: false
    readonly property string batt: UPower.displayDevice?.isLaptopBattery ? Math.round(UPower.displayDevice.percentage * 100) + "" : ""
    readonly property bool charging: !UPower.onBattery
    property bool online: false
    readonly property string layout: "us"
    readonly property string news: ""
    readonly property var player: null
    signal wrong()

    function ask() { asked = true; rest.restart() }
    Timer { id: rest; interval: 15000; onTriggered: if (root.text === "" && !root.busy) root.asked = false; else restart() }
    function nextLayout() {}
    function power(what) { if (!leaving) Quickshell.execDetached(["systemctl", what]) }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    property alias now: clock.date
    onNowChanged: net.reload()          // once a minute
    FileView { id: net; path: "/sys/class/net/wlan0/operstate"; printErrors: false; onLoaded: root.online = text().trim() === "up" }

    // the first real account
    Process {
        running: true; command: ["getent", "passwd"]
        stdout: StdioCollector { onStreamFinished: {
            const u = text.split("\n").map(l => l.split(":")).find(p => +p[2] >= 1000 && +p[2] < 60000 && !/nologin|false/.test(p[6]));
            if (!u) { root.note = "No account found"; return }
            root.user = u[0]; root.fullName = u[4].split(",")[0] || u[0];
        } }
    }

    function enter() {
        if (busy || leaving || text === "" || user === "") return;
        busy = true; note = ""; Greetd.createSession(user);
    }
    function failed(why) { busy = false; text = ""; note = why; wrong() }
    Connections {
        target: Greetd
        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) Greetd.respond(root.text);
            else if (message) root.note = message;      // e.g. locked after too many tries
        }
        function onAuthFailure(message) { root.failed(root.note || "Wrong password") }
        function onError(e) { console.warn("greetd: " + e); if (root.busy) root.failed("Cannot check the password") }   // not busy: the wrong password was told already
        function onReadyToLaunch() { root.text = ""; root.leaving = true; go.start() }
    }
    // The desktop starts when this program has ended: hand over in its first colour, so that nothing flashes
    Timer { id: go; interval: 340
        onTriggered: mark.running = true }
    Process {   // tells the start script that all went well
        id: mark; command: ["touch", (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/macgreet.ok"]
        onExited: Greetd.launch((Quickshell.env("MACGREET_SESSION") || "/usr/bin/zsh -l").split(" "), [], true)
    }

    // ---------- saving power ----------
    // Dark after a minute without input: black picture and backlight off. On battery the machine sleeps after 10.
    property bool isDark: false
    property real since: 0
    property int level: 0
    FileView { id: bl; path: "/sys/class/backlight/intel_backlight/brightness"; blockAllReads: true; printErrors: false }
    function light(v) {
        Quickshell.execDetached(["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
            "org.freedesktop.login1.Session", "SetBrightness", "ssu", "backlight", "intel_backlight", "" + v]);
    }
    function dark() {
        if (isDark || woke || busy || leaving) return;
        bl.reload(); level = parseInt(bl.text()) || level || 300;
        isDark = true; since = Date.now(); text = ""; asked = false; off.restart();
    }
    Timer { id: off; interval: 450; onTriggered: root.light(0) }     // after the fade
    function wake(): bool {
        if (!isDark || Date.now() - since < 400) return false;
        off.stop(); light(level); isDark = false; woke = true; wokeT.restart();
        clock.enabled = false; clock.enabled = true;            // the minute timer is late after sleep
        return true;
    }
    Timer { id: wokeT; interval: 300; onTriggered: root.woke = false }

    FloatingWindow {    // cage makes it as large as all screens together
        id: win; color: "black"; title: "Login"
        implicitWidth: 1920; implicitHeight: 1080
        IdleMonitor { timeout: 60; respectInhibitors: false; onIsIdleChanged: if (isIdle) root.dark(); else root.wake() }
        IdleMonitor { timeout: 600; enabled: UPower.onBattery; respectInhibitors: false; onIsIdleChanged: if (isIdle && UPower.onBattery) root.power("suspend") }
        Repeater {
            model: Quickshell.screens
            Item {
                id: page
                required property var modelData
                readonly property int originX: Math.min(...Quickshell.screens.map(s => s.x))
                readonly property int originY: Math.min(...Quickshell.screens.map(s => s.y))
                x: modelData.x - originX; y: modelData.y - originY; width: modelData.width; height: modelData.height; clip: true
                Face {
                    id: face; anchors.fill: parent; r: root; wall: root.wall; bigWall: root.wall
                    property bool ready: false
                    shown: ready && !root.leaving ? 1 : 0
                    Behavior on shown { NumberAnimation { duration: root.leaving ? 220 : 520; easing.type: Easing.OutCubic } }
                }
                Rectangle {   // black at the start, after a minute, and the desktop's first colour at the end
                    id: veil; anchors.fill: parent; color: root.leaving ? "#1c1c1e" : "black"
                    opacity: !face.ready || root.isDark || root.leaving ? 1 : 0; visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: root.leaving ? 320 : 420; easing.type: Easing.InOutQuad } }
                }
                Timer { running: true; interval: 60; onTriggered: face.ready = true }   // the picture is loaded by then
            }
        }
    }
}
