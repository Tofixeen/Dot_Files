import QtQuick

// One of the two little switches in the Control Center icon.
Rectangle {
    id: w
    property bool lit: false
    width: 16; height: 6.4; radius: 3.2; color: lit ? Theme.fg : "transparent"; border { width: 1.2; color: Theme.fg }
    Rectangle { width: 4; height: 4; radius: 2; y: 1.2; x: w.lit ? 10.8 : 1.2; color: w.lit ? Theme.bg : Theme.fg }
}
