import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Clock click: macOS Notification Center widgets, glass modules floating top-right.
// Calendar, Weather (wttr.in cache of scripts/calweather.sh), Battery, System.
// Costs nothing while closed: the weather is read only when the panel opens.
Scope {
    id: w
    property var bar
    property var s
    property var screen
    readonly property bool open: s.widgetsOpen && screen === s.screenNow
    property int monthOff: 0
    readonly property int noteH: 80
    property string openApp: ""
    readonly property var rows: {
        if (!open) return [];
        const a = []; let y = 38;
        for (const g of s.notes_.groups) {
            const l = openApp === g.app ? g.list : [g.list[0]];
            for (const n of l) { a.push({ n: n, y: y, app: g.app, count: l.length < g.list.length ? g.list.length : 1, all: g.list }); y += noteH + gap }
            if (l.length < g.list.length) y += 6;
        }
        return a;
    }
    readonly property int notesH: rows.length ? rows[rows.length - 1].y + noteH + gap + 6 : 0
    readonly property int gap: 12
    readonly property int cardW: 336
    readonly property int half: (cardW - gap) / 2
    readonly property int cardsH: 242 + gap + 138 + gap + half   // calendar, weather, battery | system
    property date today: new Date()     // renewed at every opening, else it stays on the day the bar started
    property var wx: null
    onOpenChanged: {
        if (open) { Theme.panel = Theme.look(screen.width - 348, 38, 340, cardsH); Theme.now = Date.now(); openApp = ""; monthOff = 0; today = new Date(); freshT.restart() } else freshT.stop();
    }
    Timer { id: freshT; interval: 450   // new data only after the opening animation, so nothing disturbs it
        onTriggered: { fetchP.running = true; w.s.bat_.refresh(); w.s.cpu_.refresh(); w.s.ram_.refresh(); w.s.temp_.refresh() } }

    FileView { id: wxFile; path: w.s.home + "/.cache/weather.json"; onLoaded: w.parseWx() }
    Process { id: fetchP; command: [w.s.sc + "calweather.sh", "fetch"]; onExited: wxFile.reload() }
    property string wxText: ""
    function parseWx() {
        if (wxFile.text() === wxText) return;   // same weather: do not rebuild the row of days
        wxText = wxFile.text();
        try {
            const j = JSON.parse(wxText), d = j.data ?? j, c = d.current_condition[0];
            const loc = d.nearest_area?.[0]?.areaName?.[0]?.value ?? "";
            wx = { place: loc, t: c.temp_C, feels: c.FeelsLikeC, desc: (c.weatherDesc[0].value || "").trim(), code: +c.weatherCode,
                   hi: d.weather[0].maxtempC, lo: d.weather[0].mintempC,
                   days: d.weather.map(x => ({ date: x.date, hi: x.maxtempC, lo: x.mintempC, code: +x.hourly[4].weatherCode })) };
        } catch (e) { wx = null }
    }
    function wxGlyph(c) {
        if (c === 113) return "\u{F0599}";
        if (c === 116) return "\u{F0595}";
        if (c === 119 || c === 122) return "\u{F0590}";
        if ([143, 149, 152, 248, 260].includes(c)) return "\u{F0591}";
        if ([200, 386, 389, 392, 395].includes(c)) return "\u{F0593}";
        if ([179, 182, 185, 227, 230, 281, 284, 311, 314, 317, 318, 320, 323, 326, 329, 332, 335, 338, 350, 362, 365, 368, 371, 374, 377].includes(c)) return "\u{F0598}";
        return "\u{F0597}";
    }
    function num(t) { return parseFloat((t.match(/[\d.]+/) || ["0"])[0]) }

    PanelWindow {   // closes the panel on any click outside
        screen: w.screen; visible: w.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"; exclusionMode: ExclusionMode.Ignore
        margins.top: w.bar.height
        WlrLayershell.namespace: "macbar-catcher"; WlrLayershell.layer: WlrLayer.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: w.s.widgetsOpen = false }
    }
    GlassShadow { id: shade;
        screen: w.screen; open: w.open; strength: 0.22
        bx: w.screen.width - 8 - w.cardW - 4; by: w.bar.height + 6 + 4; bw: w.cardW; bh: w.screen.height - w.bar.height - 14
        readonly property real top: w.notesH - flick.contentY
        boxes: w.rows.map(r => ({ x: 0, y: r.y - 4 - flick.contentY, w: w.cardW, h: w.noteH, r: 22 })).concat([
            { x: 0, y: top, w: w.cardW, h: cal.height, r: 26 }, { x: 0, y: top + wxCard.y, w: w.cardW, h: wxCard.height, r: 26 },
            { x: 0, y: top + pair.y, w: w.half, h: w.half, r: 26 }, { x: w.half + w.gap, y: top + pair.y, w: w.half, h: w.half, r: 26 }])
    }
    PanelWindow {
        screen: w.screen; visible: w.open
        anchors { top: true; right: true }
        margins { top: w.bar.height + 6; right: 8 }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: w.cardW + 8; implicitHeight: w.screen.height - w.bar.height - 14
        color: "transparent"
        WlrLayershell.namespace: "rofi"   // dwl live glass
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Item {
            id: panel; anchors.fill: parent
            // no animation here: dwl slides and fades the finished picture in and out, which costs no redraw
            focus: true
            Keys.onEscapePressed: w.s.widgetsOpen = false

            MouseArea { anchors.fill: parent   // the clear space around the cards closes, the cards do not
                onPressed: m => { const x = m.x - 4, y = m.y - 4; if (!shade.boxes.some(b => x >= b.x && x < b.x + b.w && y >= b.y && y < b.y + b.h)) w.s.widgetsOpen = false } }
            Flickable { id: flick; anchors.fill: parent; contentHeight: w.notesH + w.cardsH + 12; interactive: contentHeight > height; boundsBehavior: Flickable.StopAtBounds
            // ---------- Notification Center: one card per app, a click on a stack opens it ----------
            Item {
                visible: w.rows.length > 0; x: 4; width: w.cardW
                Text { x: 8; y: 9; text: "Notifications"; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold; style: Text.Raised; styleColor: Theme.panel.bright ? "#40ffffff" : "#40000000" }
                Pill { anchors.right: parent.right; y: 4; implicitHeight: 26; text: "Clear All"; onClicked: { w.openApp = ""; w.s.notes_.clearAll() } }
                Repeater { model: w.rows
                    delegate: NotifCard { required property var modelData
                        y: modelData.y; width: w.cardW; height: w.noteH; n: modelData.n; count: modelData.count; bodyLines: 2; compact: true
                        onOpened: if (count > 1) w.openApp = modelData.app; else { w.s.widgetsOpen = false; w.s.notes_.open(n) }
                        onClosed: if (count > 1) { for (const x of modelData.all) x.dismiss() } else w.s.notes_.close(n) } }
            }
            // Fixed places and heights: a Column recounts its children while the window opens, and the panel jumped in size
            Item {
                id: col; x: 4; y: 4 + w.notesH; width: w.cardW; height: w.cardsH

                // ---------- Calendar ----------
                Item {
                    id: cal; width: col.width; height: 242
                    readonly property date today: w.today
                    readonly property int weeks: Math.ceil((lead + days) / 7)
                    readonly property date first: new Date(today.getFullYear(), today.getMonth() + w.monthOff, 1)
                    readonly property int lead: (first.getDay() + 6) % 7   // weeks start on Monday
                    readonly property int days: new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
                    GlassSlab { anchors.fill: parent; cornerR: 26; look: Theme.panel }
                    Text { x: 18; y: 14; text: cal.first.toLocaleDateString(Qt.locale("en_US"), "MMMM").toUpperCase()
                           color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold }
                    Text { x: 18; y: 30; text: cal.first.getFullYear(); color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11 }
                    Row {
                        anchors { right: parent.right; rightMargin: 12; top: parent.top; topMargin: 10 } spacing: 2
                        Repeater {
                            model: [["\u{F0141}", -1], ["", 0], ["\u{F0142}", 1]]
                            delegate: Rectangle {
                                required property var modelData
                                width: 26; height: 24; radius: 12; color: nm.containsMouse ? Theme.panel.hover : "transparent"
                                Text { anchors.centerIn: parent; text: modelData[0]; color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 16 }
                                Rectangle { anchors.centerIn: parent; visible: modelData[1] === 0; width: 7; height: 7; radius: 3.5   // back to today
                                            color: w.monthOff ? Theme.panel.ink : Theme.panel.dim }
                                MouseArea { id: nm; anchors.fill: parent; hoverEnabled: true
                                    onClicked: w.monthOff = modelData[1] ? w.monthOff + modelData[1] : 0 }
                            }
                        }
                    }
                    Grid {
                        x: 12; y: 52; columns: 7; columnSpacing: 0; rowSpacing: 0
                        Repeater {
                            model: ["M", "T", "W", "T", "F", "S", "S"]
                            delegate: Text { required property string modelData; width: (cal.width - 24) / 7; height: 20
                                horizontalAlignment: Text.AlignHCenter; text: modelData; color: Theme.panel.dim
                                font.family: Theme.font; font.pixelSize: 10; font.weight: Font.DemiBold }
                        }
                        Repeater {
                            model: 42
                            delegate: Item {
                                required property int index
                                readonly property int day: index - cal.lead + 1
                                readonly property bool inMonth: day >= 1 && day <= cal.days
                                readonly property bool isToday: inMonth && w.monthOff === 0 && day === cal.today.getDate()
                                width: (cal.width - 24) / 7; height: 156 / cal.weeks   // 4 to 6 weeks fill the same space
                                visible: index < cal.weeks * 7
                                Rectangle { anchors.centerIn: parent; width: 24; height: 24; radius: 12; visible: parent.isToday; color: Theme.panel.ink }
                                Text {
                                    anchors.centerIn: parent
                                    text: new Date(cal.first.getFullYear(), cal.first.getMonth(), parent.day).getDate()
                                    color: parent.isToday ? Theme.panel.inv : parent.inMonth ? ((index % 7) > 4 ? Theme.panel.dim : Theme.panel.ink) : Theme.panel.faint
                                    font.family: Theme.font; font.pixelSize: 12; font.weight: parent.isToday ? Font.Bold : Font.Normal
                                }
                            }
                        }
                    }
                }

                // ---------- Weather ----------
                Item {
                    id: wxCard; y: cal.height + w.gap; width: col.width; height: 138
                    GlassSlab { anchors.fill: parent; cornerR: 26; look: Theme.panel }
                    MouseArea { anchors.fill: parent; onClicked: { w.s.widgetsOpen = false; w.s.run(w.s.sc + "calweather.sh toggle") } }
                    Column {
                        visible: w.wx !== null; x: 18; y: 14; spacing: 0
                        Text { width: col.width / 2 - 18; elide: Text.ElideRight; text: w.wx?.place ?? ""; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
                        Text { text: (w.wx?.t ?? "") + "°"; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 38; font.weight: Font.Light }
                    }
                    Column {
                        visible: w.wx !== null; anchors { right: parent.right; rightMargin: 18; top: parent.top; topMargin: 14 } spacing: 2
                        Text { anchors.right: parent.right; text: w.wxGlyph(w.wx?.code ?? 0); color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 22 }
                        Text { anchors.right: parent.right; width: Math.min(implicitWidth, col.width / 2 - 24); elide: Text.ElideRight; text: w.wx?.desc ?? ""; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12 }
                        Text { anchors.right: parent.right; text: "H:" + (w.wx?.hi ?? "") + "°  L:" + (w.wx?.lo ?? "") + "°"; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 12 }
                    }
                    Item {   // first day at the left edge, last at the right edge, the rest between
                        id: daysRow; visible: w.wx !== null; x: 18; width: col.width - 36; height: 34; anchors { bottom: parent.bottom; bottomMargin: 14 }
                        Repeater {
                            model: w.wx?.days ?? []
                            delegate: Column {
                                required property var modelData
                                required property int index
                                x: (daysRow.width - width) * index / Math.max(1, (w.wx?.days.length ?? 1) - 1); spacing: 2
                                Text { text: index === 0 ? "Today" : new Date(modelData.date).toLocaleDateString(Qt.locale("en_US"), "ddd")
                                       color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold }
                                Row { spacing: 6
                                    Text { text: w.wxGlyph(modelData.code); color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 15 }
                                    Text { text: modelData.hi + "° / " + modelData.lo + "°"; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 12 } }
                            }
                        }
                    }
                    Text { visible: w.wx === null; anchors.centerIn: parent; text: fetchP.running ? "Loading weather…" : "Weather unavailable"
                           color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 13 }
                }

                // ---------- Battery | System ----------
                Item {
                    id: pair; y: wxCard.y + wxCard.height + w.gap; width: col.width; height: w.half
                    Item {
                        width: w.half; height: w.half
                        GlassSlab { anchors.fill: parent; cornerR: 26; look: Theme.panel }
                        Column {
                            anchors.centerIn: parent; spacing: 10
                            Canvas {   // battery ring, like the macOS Batteries widget
                                id: ring; anchors.horizontalCenter: parent.horizontalCenter; width: 88; height: 88
                                readonly property real pct: w.bar.batPct / 100
                                readonly property color ink: w.bar.batPct <= 15 ? Theme.red : Theme.green
                                onPctChanged: requestPaint()
                                onInkChanged: requestPaint()
                                onPaint: {
                                    const g = getContext("2d"); g.reset(); g.lineWidth = 7; g.lineCap = "round";
                                    g.strokeStyle = Theme.panel.track; g.beginPath(); g.arc(44, 44, 40, 0, 2 * Math.PI); g.stroke();
                                    g.strokeStyle = ink;
                                    g.beginPath(); g.arc(44, 44, 40, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * pct); g.stroke();
                                }
                                Text { anchors.centerIn: parent; text: w.bar.filling ? "\u{F0084}" : w.bar.charging ? "\u{F06A5}" : "\u{F0079}"; color: Theme.panel.ink; font.family: Theme.sym; font.pixelSize: 26 }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter
                                   text: w.bar.batPct + "%" + (w.bar.filling ? "  charging" : w.bar.charging ? "  plugged in" : ""); color: Theme.panel.ink
                                   font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
                        }
                        MouseArea { anchors.fill: parent; onClicked: { w.s.widgetsOpen = false; w.bar.openMenuAt("battery", w.bar.width - 300) } }
                    }
                    Item {
                        x: w.half + w.gap; width: w.half; height: w.half
                        GlassSlab { anchors.fill: parent; cornerR: 26; look: Theme.panel }
                        Column {
                            id: sys; anchors { fill: parent; margins: 18 } spacing: 14
                            Text { text: "System"; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold }
                            Repeater {
                                model: 3   // fixed: the bars slide to new values instead of being rebuilt
                                delegate: Column {
                                    id: stat
                                    required property int index
                                    readonly property string val: [w.s.cpu_.text, w.s.ram_.text, w.s.temp_.text][index]
                                    readonly property real part: Math.max(0, Math.min(1, w.num(val) / 100))
                                    width: sys.width; spacing: 4
                                    Row { width: parent.width
                                        Text { width: parent.width / 2; text: ["CPU", "Memory", "Temp"][stat.index]; color: Theme.panel.dim; font.family: Theme.font; font.pixelSize: 11 }
                                        Text { width: parent.width / 2; horizontalAlignment: Text.AlignRight; text: stat.val; color: Theme.panel.ink; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold } }
                                    Rectangle { width: parent.width; height: 4; radius: 2; color: Theme.panel.track
                                        Rectangle { height: 4; radius: 2; width: parent.width * stat.part; Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } } color: stat.part > 0.8 ? Theme.red : Theme.accent } }
                                }
                            }
                        }
                        MouseArea { anchors.fill: parent; onClicked: { w.s.widgetsOpen = false; w.s.run(w.s.toolTerm + "-e btop") } }
                    }
                }
            }
            }
        }
    }
}
