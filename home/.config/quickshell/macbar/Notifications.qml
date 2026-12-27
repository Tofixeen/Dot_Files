import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications

// Notifications like macOS: banners slide in at the top right, stay while the pointer is on them, and then
// wait in the Notification Center (click on the clock). Swipe right or ✕ closes, a click opens the app.
// Focus hides the banners; urgent ones always show and stay. dwl draws the slide, the fade and the shadow.
// mako is only the fallback: D-Bus starts it when the bar is not running.
Scope {
    id: ns
    property var s
    property var popups: []             // banners on the screen, newest first
    readonly property var all: server.trackedNotifications.values
    readonly property var groups: {     // for the Notification Center: newest first, by app
        const g = [], at = {};
        for (const n of all.slice().reverse()) { const k = n.appName || "?"; if (at[k] === undefined) { at[k] = g.length; g.push({ app: k, list: [] }) } g[at[k]].list.push(n) }
        return g;
    }
    // for the lock screen: which are open (number and program, not the text); in memory only
    onAllChanged: notes.setText(JSON.stringify(all.map(n => [n.id, n.appName || ""])))
    FileView { id: notes; path: Quickshell.env("XDG_RUNTIME_DIR") + "/macbar-notes.json"; preload: false; printErrors: false }
    Connections { target: ns.s; function onWidgetsOpenChanged() { if (ns.s.widgetsOpen) ns.popups = [] } }   // they are in the panel now
    function hide(n) { popups = popups.filter(p => p && p !== n) }
    function close(n) { hide(n); n.dismiss() }
    function clearAll() { popups = []; for (const n of all.slice()) n.dismiss() }
    function open(n) {
        const a = n.actions.find(x => x.identifier === "default");
        if (a) a.invoke();
        const want = [n.desktopEntry, n.appName].filter(x => x).map(x => x.toLowerCase());
        const t = ToplevelManager.toplevels.values.find(t => want.some(w => t.appId.toLowerCase() === w || t.appId.toLowerCase().split(".").pop() === w));
        if (t) t.activate();
        hide(n); if (!n.resident) n.dismiss();
    }
    NotificationServer {
        id: server
        keepOnReload: true; persistenceSupported: true; bodyMarkupSupported: true; bodyHyperlinksSupported: true
        actionsSupported: true; imageSupported: true
        onNotification: n => {
            n.tracked = true;
            const o = Object.assign({}, Theme.times); o[n.id] = Date.now(); Theme.times = o; Theme.now = Date.now();
            for (const old of ns.all.slice(0, Math.max(0, ns.all.length - 60))) old.dismiss();
            if (n.lastGeneration || (ns.s.focusOn && n.urgency !== NotificationUrgency.Critical) || ns.s.widgetsOpen) return;
            ns.s.look();
            show.queue.push(n); show.start();
        }
    }
    Timer { id: show; interval: 60; property var queue: []   // the brightness behind the banner is known by then
        onTriggered: { if (!ns.popups.length) ns.chosen = ns.s.screenNow; const q = queue.filter(n => n && n.tracked); queue = []; ns.popups = q.reverse().concat(ns.popups.filter(p => p && p.tracked)).slice(0, 4) } }

    property var chosen: null           // screen of the banners: the active one when the first came
    readonly property var at: Quickshell.screens.includes(chosen) ? chosen : s.screenNow
    property var heights: ({})
    function above(n) { let y = 0; for (const p of popups) { if (p === n) break; y += (heights[p?.id] ?? 72) + 10 } return y }
    Variants {
        model: ns.popups
        PanelWindow {
            id: win
            required property var modelData
            readonly property var n: modelData
            screen: ns.at
            anchors { top: true; right: true }
            readonly property real place: (ns.s.barVisible ? 28 : 0) + 10 + ns.above(n)
            property real posY: place
            onPlaceChanged: posY = place
            Behavior on posY { enabled: win.backingWindowVisible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            margins { top: Math.round(win.posY); right: 12 }
            exclusionMode: ExclusionMode.Ignore; color: "transparent"
            implicitWidth: 352; implicitHeight: card.implicitHeight
            WlrLayershell.namespace: "notifications"; WlrLayershell.layer: WlrLayer.Overlay
            Component.onCompleted: tell()
            onHeightChanged: tell()
            function tell() { const h = Object.assign({}, ns.heights); h[n.id] = card.implicitHeight; ns.heights = h }
            Connections { target: win.n; function onClosed() { ns.hide(win.n) }
                function onBodyChanged() { life.restart() } function onSummaryChanged() { life.restart() } }
            readonly property int ms: n.urgency === NotificationUrgency.Critical || n.expireTimeout === 0 ? 0 : n.expireTimeout > 0 ? n.expireTimeout * (n.expireTimeout < 100 ? 1000 : 1) : n.urgency === NotificationUrgency.Low ? 3000 : 5500
            Timer { id: life; interval: Math.max(1, win.ms); running: win.ms > 0 && !card.hovered && !drag.active
                onTriggered: { ns.hide(win.n); if (win.n.transient) win.n.expire() } }
            NotifCard {
                id: card; width: parent.width; height: parent.height; n: win.n
                look: Theme.look(win.screen.width - 364, win.place, 352, card.implicitHeight)
                opacity: 1 - Math.min(1, x / 260)
                onOpened: ns.open(win.n)
                onClosed: ns.close(win.n)
                DragHandler { id: drag; yAxis.enabled: false; xAxis.minimum: 0
                    onActiveChanged: if (!active) { if (card.x > 90) ns.hide(win.n); else back.start() } }
                NumberAnimation { id: back; target: card; property: "x"; to: 0; duration: 220; easing.type: Easing.OutCubic }
            }
        }
    }
}
