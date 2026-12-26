import QtQuick

// The state of one screen in dwl: desktops, layout, window in front. Filled by Dwl.qml.
QtObject {
    property var owner
    property string name: ""
    property var tags: []
    property string symbol: ""
    property string title: ""
    property string appid: ""
    property bool floating: false
    property bool fullscreen: false   // a full screen window is shown (its own space, src/dwl/space.h)
    function send(line) { owner.send(name ? "@" + name + " " + line : line) }
    function view(i) { send("view " + (1 << i)) }
    function toggleview(i) { send("toggleview " + (1 << i)) }
}
