import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// macOS volume / brightness indicator: glass pill at the top right with name, percentage and level.
// Event-driven: volume from PipeWire, brightness from inotify on the backlight file (no polling).
Scope {
    id: osd
    property var bar
    property var s                       // shell root
    property bool open: false
    readonly property var look: Theme.look(bar.width - 302, 36, 292, 64)
    property bool shown: false           // stays true while fading out
    property bool sound: true
    property bool ready: false           // false at start and just after the output device changed
    property int light: -1
    readonly property int value: sound ? (s.volMuted ? 0 : s.volPct) : Math.max(0, light)

    function show(isSound) {
        if (!ready || bar.screen !== s.screenNow || bar.active !== "" || s.ccOpen) return;   // a slider is already on the screen
        sound = isSound; shown = true; open = true;
        fadeT.stop(); hideT.restart();
    }
    Timer { id: hideT; interval: 1500; onTriggered: { osd.open = false; fadeT.restart() } }
    Timer { id: fadeT; interval: 260; onTriggered: osd.shown = false }
    Timer { id: settleT; interval: 1000; running: true; onTriggered: osd.ready = true }

    Connections {
        target: osd.s
        function onSinkChanged() { osd.ready = false; settleT.restart() }
        function onVolPctChanged() { osd.show(true) }
        function onVolMutedChanged() { osd.show(true) }
    }
    FileView { id: maxF; path: "/sys/class/backlight/intel_backlight/max_brightness"; blockLoading: true }
    FileView {
        path: "/sys/class/backlight/intel_backlight/brightness"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const p = Math.round(100 * parseInt(text()) / parseInt(maxF.text()));
            if (isNaN(p)) return;
            const first = osd.light < 0;
            osd.light = p; osd.s.light_.text = String(p);
            if (!first) osd.show(false);
        }
    }

    PanelWindow {
        screen: osd.bar.screen; visible: osd.shown
        anchors { top: true; right: true }
        margins { top: (osd.s.barVisible ? osd.bar.height : 0) + 8; right: 10 }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 292; implicitHeight: 64
        color: "transparent"
        mask: Region {}                  // clicks go through
        WlrLayershell.namespace: "rofi"  // dwl live glass
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
            anchors.fill: parent
            opacity: osd.open ? 1 : 0; scale: osd.open ? 1 : 0.94
            transformOrigin: Item.Top
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
            GlassSlab { anchors.fill: parent; cornerR: 22; look: osd.look }
            Text {
                x: 18; y: 11; text: osd.sound ? (osd.s.volMuted ? "Sound (muted)" : "Sound") : "Display"
                color: osd.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
            }
            Text {
                anchors { right: parent.right; rightMargin: 18 } y: 11; text: osd.value + "%"
                color: osd.look.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
            Text {
                x: 18; anchors.verticalCenter: track.verticalCenter
                text: osd.sound ? osd.bar.volGlyph : "\u{F00DF}"
                color: osd.look.ink; font.family: Theme.sym; font.pixelSize: 16
            }
            Rectangle {
                id: track; x: 44; y: 41; width: parent.width - x - 18; height: 6; radius: 3
                color: osd.look.press
                Rectangle {
                    width: parent.width * Math.min(1, osd.value / 100); height: parent.height; radius: 3
                    color: osd.look.ink
                    Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
