import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// The Downloads stack of the Dock: the newest files fan out above its icon, like macOS; with the Dock at a side they stand beside it.
PanelWindow {
    id: fan
    property var s
    property int edge: 70               // thickness of the Dock
    property string pos: "bottom"
    readonly property bool vert: pos !== "bottom"
    readonly property bool flip: pos === "left"         // names on the right of the pictures
    readonly property int bottomGap: vert ? Math.max(0, screen.height - cx - 32) : edge
    property real cx: 0                 // centre of the Dock icon on the screen, along the Dock
    readonly property real base: !vert ? cx - margins.left : flip ? 40 : width - 40
    property bool open: false
    property var files: []              // { name, dir } newest first
    property int more: 0
    readonly property string dir: s.home + "/Downloads"
    readonly property int step: 50
    readonly property int most: Math.min(10, Math.floor((screen.height - bottomGap - 60) / step) - 1)
    function show(x) { cx = x; endT.stop(); list.running = true }
    function close() { if (!open) return; open = false; endT.restart() }
    function openFolder() { Quickshell.execDetached(["nautilus", "--new-window", dir]) }
    function pick(i) { if (i < files.length) Quickshell.execDetached(["xdg-open", dir + "/" + files[i].name]); else openFolder(); close() }
    Process { id: list
        command: ["sh", "-c", "find \"$1\" -mindepth 1 -maxdepth 1 ! -name '.*' -printf '%T@\\t%Y\\t%f\\n' 2>/dev/null | sort -rn", "sh", fan.dir + "/"]
        stdout: StdioCollector { onStreamFinished: {
            const l = text.split("\n").filter(x => x).map(x => { const p = x.split("\t"); return { name: p.slice(2).join("\t"), dir: p[1] === "d" } });
            fan.more = Math.max(0, l.length - fan.most); fan.files = l.slice(0, fan.most); fan.hi = -1; fan.visible = true; fan.open = true; keys.forceActiveFocus() } } }
    Timer { id: endT; interval: 260; onTriggered: fan.visible = false }

    readonly property var kinds: ({ png: "image", jpg: "image", jpeg: "image", webp: "image", gif: "image", bmp: "image", svg: "image",
        mp4: "video", mkv: "video", webm: "video", mov: "video", avi: "video", mp3: "audio", flac: "audio", ogg: "audio", wav: "audio", m4a: "audio",
        pdf: "pdf", zip: "zip", gz: "zip", xz: "zip", zst: "zip", "7z": "zip", rar: "zip", tar: "zip" })
    function kind(f) { return f.dir ? "folder" : kinds[f.name.split(".").pop().toLowerCase()] ?? "file" }
    function iconOf(k) { return Quickshell.iconPath({ folder: "folder", image: "image-x-generic", video: "video-x-generic", audio: "audio-x-generic", pdf: "application-pdf", zip: "application-zip" }[k] ?? "text-x-generic", "text-x-generic") }

    visible: false
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { left: true; bottom: true }
    margins { left: Math.round(Math.max(0, Math.min(screen.width - width, flip ? edge : vert ? screen.width - edge - width : cx - 330))); bottom: bottomGap }
    implicitWidth: 470
    implicitHeight: Math.max(1, (files.length + 1) * step + 24)
    WlrLayershell.namespace: "dock"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    property int hi: -1
    Item { id: keys; focus: true
        Keys.onPressed: e => {
            const n = fan.files.length + 1;
            if (e.key === Qt.Key_Escape) fan.close();
            else if (e.key === Qt.Key_Up) fan.hi = (fan.hi + 1) % n;
            else if (e.key === Qt.Key_Down) fan.hi = (fan.hi + n - (fan.hi < 0 ? 0 : 1)) % n;
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && fan.hi >= 0) fan.pick(fan.hi);
            else return;
            e.accepted = true } }
    MouseArea { anchors.fill: parent; onPressed: fan.close() }
    Repeater {
        model: fan.files.length + 1     // the last one, on top: the folder itself
        delegate: Item {
            id: it
            required property int index
            readonly property bool last: index === fan.files.length
            readonly property var f: last ? null : fan.files[index]
            readonly property string k: f ? fan.kind(f) : ""
            property real p: 0          // 0 = in the Dock icon, 1 = in place
            Component.onCompleted: p = Qt.binding(() => fan.open ? 1 : 0)
            Behavior on p { SequentialAnimation {
                PauseAnimation { duration: fan.open ? it.index * 12 : 0 }
                NumberAnimation { duration: fan.open ? 300 : 200; easing.type: fan.open ? Easing.OutBack : Easing.InCubic; easing.overshoot: 0.7 } } }
            readonly property real bend: (fan.pos === "right" ? -0.95 : 0.95) * index * index   // leans away from the Dock, like a hand of cards
            x: fan.base + bend * p; y: fan.height - 32 - index * fan.step * p
            opacity: Math.min(1, Math.max(0, p * 1.4)); scale: 0.4 + 0.6 * p; rotation: index * (fan.pos === "right" ? -0.7 : 0.7) * p
            transformOrigin: Item.TopLeft
            Image {
                visible: !it.last; x: -20; y: -20; width: 40; height: 40
                source: !it.f ? "" : it.k === "image" ? "file://" + encodeURI(fan.dir + "/" + it.f.name).replace(/#/g, "%23").replace(/\?/g, "%3F") : fan.iconOf(it.k)
                sourceSize: Qt.size(96, 96); fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true; mipmap: true
                onStatusChanged: if (status === Image.Error) source = fan.iconOf(it.k)
            }
            Item {
                x: fan.flip ? (it.last ? -20 : 30) : (it.last ? 20 : -30) - width; y: -13; width: t.contentWidth + 22; height: 26
                GlassSlab { anchors.fill: parent; cornerR: 13; look: Theme.panel0; bezel: 5 }
                Rectangle { anchors.fill: parent; radius: 13; color: Theme.deep; visible: fan.hi === it.index }
                Text { id: t; anchors.centerIn: parent; color: fan.hi === it.index ? "white" : Theme.fg; font.family: Theme.font; font.pixelSize: 13
                    width: Math.min(implicitWidth, 230); elide: Text.ElideMiddle
                    text: !it.last ? it.f.name : fan.more > 0 ? fan.more + " More in Finder" : "Open in Finder" }
            }
            MouseArea { x: fan.flip ? -24 : -300; y: -24; width: 324; height: 48; hoverEnabled: true
                onEntered: fan.hi = it.index; onExited: if (fan.hi === it.index) fan.hi = -1
                onClicked: fan.pick(it.index) }
        }
    }
}
