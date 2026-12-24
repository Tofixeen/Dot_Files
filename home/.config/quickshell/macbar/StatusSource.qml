import QtQuick
import Quickshell
import Quickshell.Io

// Runs one of the waybar status scripts and keeps its JSON {text,class,tooltip}.
// interval 0 = the script streams lines by itself (event-driven); else rerun every N s.
Scope {
    id: s
    property var command: []
    property int interval: 0
    property string text: ""
    property string cls: ""
    property string tip: ""
    function refresh() { if (!p.running) p.running = true }

    Process {
        id: p
        command: s.command
        running: true
        stdout: SplitParser {
            onRead: data => {
                try {
                    const j = JSON.parse(data);
                    if (typeof j !== "object" || j === null) throw 0;
                    s.text = j.text ?? ""; const c = j["class"] ?? ""; s.cls = Array.isArray(c) ? (c.find(x => /^w\d+$/.test(x)) ?? c.join(" ")) : c; s.tip = j.tooltip ?? "";
                } catch (e) { s.text = data.trim(); }
            }
        }
        onExited: if (s.interval === 0) again.start()
    }
    Timer { interval: s.interval * 1000; running: s.interval > 0; repeat: true; onTriggered: s.refresh() }
    Timer { id: again; interval: 5000; onTriggered: s.refresh() }   // a streaming script died
}
