import QtQuick
import Quickshell
import Quickshell.Io

// dwl tags, layout and focused window through ~/.local/bin/dwl-state (dwl-ipc-v2), for every screen.
// The properties here are those of the active screen (the one that gets the shortcuts); on(name) gives one screen.
Scope {
    id: d
    property string active: ""        // name of the active screen
    property var outs: ({})           // name -> DwlScreen
    Component { id: outC; DwlScreen { owner: d } }
    DwlScreen { id: none; owner: d }
    readonly property var cur: outs[active] ?? none
    readonly property bool fullscreen: cur.fullscreen
    function on(name) { return outs[name] ?? none }
    function send(line) { p.write(line + "\n") }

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
                    if (j.gone) { const l = Object.assign({}, d.outs), old = l[j.gone]; delete l[j.gone]; d.outs = l; if (old) old.destroy(1000); return }
                    let o = d.outs[j.out];
                    if (!o) { o = outC.createObject(d, { name: j.out }); const l = Object.assign({}, d.outs); l[j.out] = o; d.outs = l }
                    o.tags = j.tags; o.symbol = j.symbol; o.title = j.title;
                    o.appid = j.appid; o.floating = j.floating !== 0; o.fullscreen = j.fullscreen !== 0;
                    if (j.active) d.active = j.out;
                } catch (e) {}
            }
        }
        onExited: again.start()
    }
    Timer { id: again; interval: 2000; onTriggered: p.running = true }
}
