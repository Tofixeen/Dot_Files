import QtQuick

// A macOS menu-bar entry: glyph and/or label; highlighted while its menu is open.
// With `menu` set, a click opens that menu. Hovering never switches menus (the user does not want it).
Item {
    id: b
    property var bar
    property string menu: ""
    property bool direct: false   // left click runs onLeft, right click opens the menu
    property string glyph: ""
    property real glyphSize: 15
    property string label: ""
    property bool bold: false
    property color tint: Theme.fg
    property string tip: ""
    property var onLeft: null
    property var onHover: null
    property var onRight: null
    property var onMiddle: null
    property var onWheelUp: null
    property var onWheelDown: null
    default property alias extra: row.data
    readonly property bool active: menu !== "" && bar && bar.active === menu
    implicitWidth: row.implicitWidth + 16
    implicitHeight: 24
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Item {   // liquid glass capsule while hovered / open
        anchors.fill: parent
        opacity: b.active || (ma.containsMouse && (b.onLeft || b.menu)) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 110 } }
        GlassSlab { anchors.fill: parent; cornerR: height / 2; light: true; tint: b.active || ma.pressed ? 0.34 : 0.20; sheen: 0.22; border: false; bezel: 6; rimStrength: 1 }
    }
    Row {
        id: row; anchors.centerIn: parent; spacing: 5
        Text {
            visible: b.glyph !== ""; anchors.verticalCenter: parent.verticalCenter
            text: b.glyph; color: b.tint; font.family: Theme.sym; font.pixelSize: b.glyphSize
        }
        Text {
            visible: b.label !== ""; anchors.verticalCenter: parent.verticalCenter
            text: b.label; color: b.tint
            renderType: Text.CurveRendering   // titles that appear later got coloured edges otherwise
            font.family: Theme.font; font.pixelSize: 13
            font.weight: b.bold ? Font.Bold : Font.Medium
        }
    }
    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onEntered: {
            if (b.onHover) b.onHover();
            b.bar.s.look();
            if (b.tip !== "" && b.bar.active === "") b.bar.showTip(b, b.tip);
        }
        onExited: b.bar.hideTip()
        onPressed: b.bar.hideTip()
        onClicked: m => {
            // a right click opens the menu too, unless the item has something of its own for it
            if (b.menu !== "" && (m.button === (b.direct ? Qt.RightButton : Qt.LeftButton) || m.button === Qt.RightButton && !b.onRight)) { b.bar.toggleMenu(b.menu, b); return; }
            const f = m.button === Qt.RightButton ? b.onRight : m.button === Qt.MiddleButton ? b.onMiddle : b.onLeft;
            if (f) f();
        }
        onWheel: w => { const f = w.angleDelta.y > 0 ? b.onWheelUp : b.onWheelDown; if (f) f(); }
    }
}
