pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../../../services"

// Screen-text capture: the host's OCR chip. Always visible, because it is an
// action rather than a state.
Item {
    id: root

    required property string edge
    required property real scale

    implicitWidth: btn.implicitWidth
    implicitHeight: btn.implicitHeight

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "eye"
        onClicked: Quickshell.execDetached(["kestrel-capture-text"])
    }
}
