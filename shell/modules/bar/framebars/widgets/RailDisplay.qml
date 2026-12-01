pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../../../services"

// Display brightness: a glyph that takes a hover wheel, the same gesture the
// audio widgets use. The number in the tooltip-free bar stays out of the way,
// since brightness is adjusted by feel rather than read.
Item {
    id: root

    required property string edge
    required property real scale

    implicitWidth: btn.implicitWidth
    implicitHeight: btn.implicitHeight

    function nudge(delta) {
        Quickshell.execDetached(["kestrel-brightness-display", (delta > 0 ? "+5%" : "5%-")]);
    }

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "video-display"
        scrollable: true
        onScrolled: delta => root.nudge(delta)
    }
}
