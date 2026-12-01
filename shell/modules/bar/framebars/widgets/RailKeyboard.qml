pragma ComponentBehavior: Bound

import QtQuick
import "../../../../services"

// The active keyboard layout, upper-cased the way a bar chip reads. Self-hides
// when the compositor reports nothing.
Item {
    id: root

    required property string edge
    required property real scale

    readonly property string layout: (KeyboardLayout.variant || "").toUpperCase()
    readonly property bool selfShown: root.layout.length > 0

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "input-keyboard"
        label: root.layout
        interactive: false
    }
}
