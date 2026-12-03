import QtQuick
import "../Singletons"

Rectangle {
    id: root

    property bool hovered: false
    property real s: 1

    // Sharp, like the bar: the desktop frame has no rounded plates.
    radius: 0
    color: Theme.surface
    border.width: 1
    border.color: root.hovered ? Theme.lineStrong : Theme.line

    Behavior on border.color { ColorAnimation { duration: Theme.quick } }
}
