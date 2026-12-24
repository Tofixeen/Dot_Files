pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Colours come from the wallpaper: scripts/theme writes ~/.cache/theme/sh.
// The file is watched, so a new wallpaper recolours the bar at once.
Singleton {
    id: t
    property var v: ({})
    property int rev: 0
    readonly property string dir: Quickshell.env("HOME") + "/.cache/theme/"
    function c(k, d) { return v[k] ? "#" + v[k] : d }
    property color accent: c("accent", "#0a84ff")
    Behavior on accent { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color bright: c("bright", "#5e9eff")
    Behavior on bright { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color bg: c("bg", "#1c1c1e")
    Behavior on bg { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color surface: c("surface", "#2c2c2e")
    Behavior on surface { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color raised: c("raised", "#3a3a3c")
    Behavior on raised { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color line: c("line", "#48484a")
    Behavior on line { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color fg: c("fg", "#f2f2f7")
    Behavior on fg { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color dim: Qt.tint(c("dim", "#aeaeb2"), "#73ffffff")   // lightened: must stay readable on glass
    Behavior on dim { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property color accent2: c("accent2", "#64d2ff")
    property color glow: c("glow", "#d0dcff")
    Behavior on glow { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    Behavior on accent2 { ColorAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    // Glass that fits what is behind it, like macOS: `grid` is how bright the screen is (48x27 cells, 0-255, from
    // dwl-state "look"). look() takes the part a panel covers and picks dark glass with white text or light glass
    // with dark text, whichever can stay clearer, and only as much tint as the text needs to be readable.
    property var grid: []
    property bool held: false           // a panel is open: do not measure, it would see itself
    property real sw: 1920
    property real sh: 1080
    property real now: Date.now()       // for "5m ago"
    property var times: ({})            // when each notification came
    readonly property var panel0: make(false, 0.45)
    property var panel: panel0          // of the one large panel that is open (widgets, Control Center, Spotlight, Apps)
    function look(x, y, w, h) {
        if (grid.length < 1296) return panel0;
        const c0 = Math.max(0, Math.min(47, Math.floor(x / sw * 48))), c1 = Math.max(c0, Math.min(47, Math.floor((x + w) / sw * 48)));
        const r0 = Math.max(0, Math.min(26, Math.floor(y / sh * 27))), r1 = Math.max(r0, Math.min(26, Math.floor((y + h) / sh * 27)));
        const l = [];
        for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) l.push(grid[r * 48 + c]);
        l.sort((a, b) => a - b);
        const lo = l[Math.floor(l.length * 0.08)], hi = l[Math.floor((l.length - 1) * 0.92)];
        const dark = Math.max(0.34, Math.min(0.9, (hi - 90) / Math.max(1, hi - 50))), light = Math.max(0.36, Math.min(0.9, (188 - lo) / Math.max(1, 238 - lo)));
        return make(light < dark, Math.min(light, dark));
    }
    function make(b, a) {
        const k = o => b ? Qt.rgba(0, 0, 0, o) : Qt.rgba(1, 1, 1, o);
        return { bright: b, a: a, ink: b ? "#1d1d1f" : "#ffffff", inv: b ? "#ffffff" : "#1d1d1f", dim: k(b ? 0.68 : 0.76), faint: k(0.36),
                 track: k(b ? 0.10 : 0.16), press: k(b ? 0.18 : 0.28), hover: k(b ? 0.08 : 0.13), line: k(b ? 0.13 : 0.18), field: b ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(0, 0, 0, 0.24) };
    }
    readonly property color inkRed: "#c4000f"
    // the accent, darkened until white text on it has a contrast of 4.5
    readonly property color deep: { let c = accent; for (let i = 0; i < 24 && lum(c) > 0.183; i++) c = Qt.darker(c, 1.05); return c }
    function lum(c) { const f = x => x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b) }
    readonly property color red: "#ff453a"
    readonly property color orange: "#ff9f0a"
    readonly property color green: "#30d158"
    readonly property string font: "Inter Variable"
    readonly property string sym: "Symbols Nerd Font"
    // pango markup from the status scripts -> Qt rich text
    function pango(s) {
        return (s ?? "").replace(/&(?!amp;|lt;|gt;|quot;|#)/g, "&amp;")
            .replace(/<span\s+color=(['"])(.*?)\1\s*>/g, '<font color="$2">')
            .replace(/<\/span>/g, "</font>").replace(/\n/g, "<br>").replace(/  /g, " &nbsp;");
    }
    function icon(name) { return "file://" + dir + name + ".svg" }

    FileView {
        path: t.dir + "sh"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const o = {};
            for (const l of text().split("\n")) {
                const i = l.indexOf("=");
                if (i > 0) o[l.slice(0, i)] = l.slice(i + 1).trim();
            }
            t.v = o; t.rev++;
        }
    }
}
