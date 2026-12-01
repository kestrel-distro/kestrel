pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../../../services"
import "../../../../components"

// The Kestrel mark at the head of the bar. It draws the shipped bird emblem
// through SymbolIcon, which rasterises the vector and flattens it to one
// colour, so the mark follows the theme accent at any size instead of carrying
// a baked-in tint. Clicking it opens the launcher.
Item {
    id: root

    required property string edge
    required property real scale

    // The host passes the rail's scale; guard it so the widget never reports a
    // NaN width, which would drop the whole zone.
    readonly property real factor: (typeof scale === "number" && scale > 0) ? scale : 1
    readonly property real markPx: Math.max(16, 27 * factor)

    // Air on both sides of the centred mark, so the leading gap is half of it.
    // The hit target is still the whole item.
    implicitWidth: markPx + 14 * factor
    implicitHeight: markPx + 14 * factor

    SymbolIcon {
        anchors.centerIn: parent
        name: "kestrel"
        size: root.markPx
        color: Theme.primary
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached(["kestrel-menu", "toggle", "root"])
    }
}
