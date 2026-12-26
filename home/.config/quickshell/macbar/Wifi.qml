import QtQuick
import Quickshell
import Quickshell.Io

// Wi‑Fi through iwd (helper/iwd-wifi.c). Passwords are typed in the AuthDialog and go to iwd over a pipe.
Scope {
    id: w
    property var dialog
    property var s
    property bool powered: true
    property bool scanning: false
    property var nets: []
    readonly property string bin: Quickshell.env("HOME") + "/.local/bin/iwd-wifi"
    function take(t) { try { const j = JSON.parse(t); powered = j.powered; nets = j.nets } catch (e) {} }
    function refresh() { listP.running = true }
    Component.onCompleted: refresh()
    function scan() { scanning = true; scanP.running = true }
    Process { id: listP; command: [w.bin, "list"]; stdout: StdioCollector { onStreamFinished: w.take(text) } }
    Process { id: scanP; command: [w.bin, "scan"]; stdout: StdioCollector { onStreamFinished: { w.take(text); w.scanning = false } } }
    Timer { id: later; interval: 1200; property int n: 0; onTriggered: { w.refresh(); w.s.wifi_.refresh(); if (++n < 3) restart() } }
    function soon() { later.n = 0; later.restart() }
    function forget(n) { Quickshell.execDetached([bin, "forget", n.path]); soon() }
    function autoJoin(n, on) { Quickshell.execDetached([bin, "auto", n.path, on ? "on" : "off"]); soon() }
    function rejoin(n) { Quickshell.execDetached(["sh", "-c", '"$0" disconnect; sleep 1; exec "$0" connect "$1" </dev/null', bin, n.path]); soon() }
    function disconnect() { Quickshell.execDetached([bin, "disconnect"]); soon() }

    property var net: null              // being joined
    property string pw: ""              // typed already: the next question gets it
    property bool renew: false          // the saved password was wrong: forget it first
    function join(n) { if (n.on || joinP.running) return; net = n; pw = ""; renew = false; joinP.command = [bin, "connect", n.path]; joinP.running = true }
    function joinHidden() {
        dialog.ask({ icon: "\u{F05A9}", title: "Join another Wi‑Fi network", text: "Enter the name and the password of the network.", ok: "Join", doing: "Joining",
            fields: [{ name: "Network Name", min: 1 }, { name: "Password", secret: true, min: 0 }],
            accept: v => { net = { ssid: v[0], hidden: true }; pw = v[1]; joinP.command = [bin, "hidden", v[0]]; joinP.running = true }, cancel: () => stop() });
    }
    function stop() { joinP.running = false; pw = ""; net = null }
    function ask(why) {
        const n = net;
        dialog.ask({ icon: "\u{F05A9}", title: "The Wi‑Fi network “" + n.ssid + "” requires a password.", text: why ? "" : "Type it below to join.", ok: "Join", doing: "Joining",
            fields: [{ name: "Password", secret: true, min: 8 }], cancel: () => stop(),
            accept: v => {
                if (joinP.running) { joinP.write(v[0] + "\n"); return }   // iwd is waiting for it
                net = n; pw = v[0];
                if (renew) { renew = false; forgetP.command = [bin, "forget", n.path]; forgetP.running = true } else { joinP.command = n.hidden ? [bin, "hidden", n.ssid] : [bin, "connect", n.path]; joinP.running = true }
            } });
        if (why) dialog.fail(why);
    }
    Process { id: forgetP; onExited: { joinP.command = [w.bin, "connect", w.net.path]; joinP.running = true } }
    Process {
        id: joinP; stdinEnabled: true
        stdout: SplitParser { onRead: l => {
            const n = w.net; if (!n) return;
            if (l === "ask") { if (w.pw) { joinP.write(w.pw + "\n"); w.pw = "" } else w.ask(""); return }
            w.pw = "";
            if (l === "ok") { w.dialog.done(); w.net = null; w.soon(); return }
            const e = l.split(" ")[1];
            w.soon();
            if (e === "NotConfigured") w.tell("“" + n.ssid + "” is a company network", "iwd needs a profile for it in /var/lib/iwd. Ask the administrator for the settings.");
            else if (e === "NotFound" || n.hidden && e !== "Failed") w.dialog.visible ? w.dialog.fail("The network could not be found.") : w.tell("The network could not be found.", "");
            else if (e === "Aborted" || e === "Canceled") w.dialog.done();
            else if (n.sec === "open") w.tell("Could not join “" + n.ssid + "”", "Move closer to the router and try again.");
            else { w.renew = !!n.known && !w.dialog.visible;   // refused with the saved password
                if (w.dialog.visible) w.dialog.fail("Wrong password, or the signal is too weak. Try again."); else w.ask("Could not join with the saved password.") }
        } }
    }
    function tell(title, text) { net = null; dialog.ask({ icon: "\u{F05AA}", title: title, text: text, ok: "OK" }) }
}
