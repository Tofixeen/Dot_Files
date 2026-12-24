import QtQuick
import Quickshell
import Quickshell.Io

// dwl tags, layout and focused window through ~/.local/bin/dwl-state (dwl-ipc-v2).
Scope {
    id: d
    property var tags: []
    property string symbol: ""
    property string title: ""
    property string appid: ""
    property bool floating: false
    property bool fullscreen: false   // a full screen window is shown (its own space, src/dwl/space.h)
    function send(line) { p.write(line + "\n") }
    function view(i) { send("view " + (1 << i)) }
    function toggleview(i) { send("toggleview " + (1 << i)) }

    Process {
        id: p
        command: [Quickshell.env("HOME") + "/.local/bin/dwl-state"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => {
                try {
                    const j = JSON.parse(data);
                    if (j.look) { if (!Theme.held) Theme.grid = j.look; return }
                    d.tags = j.tags; d.symbol = j.symbol; d.title = j.title;
                    d.appid = j.appid; d.floating = j.floating !== 0; d.fullscreen = j.fullscreen !== 0;
                } catch (e) {}
            }
        }
        onExited: again.start()
    }
    Timer { id: again; interval: 2000; onTriggered: p.running = true }
}
