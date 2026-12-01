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
    readonly property real markPx: Math.max(14, 24 * factor)

    // A couple of pixels of air, not a widget's worth: the mark is the first
    // thing on the bar and reads as the bar's corner. The hit target is still
    // the whole item, so shrinking the padding does not shrink the click.
    implicitWidth: markPx + 4 * factor
    implicitHeight: markPx + 4 * factor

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
