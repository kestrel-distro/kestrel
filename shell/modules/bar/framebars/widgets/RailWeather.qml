pragma ComponentBehavior: Bound

import QtQuick
import "../../barstyles/nomarchy/plugins/panels/weather" as WeatherPlugin

// The rail's climate chip is the vendored weather plugin widget — the same
// code the reference bar mounts, unmodified. The label comes from the
// widget's own panel, and the click toggles the climate overview, anchored
// to this chip.
Item {
    id: root

    required property string edge
    required property real scale
    property var railBar: null

    // Kept for the host's Connections. The chip no longer asks the frame for
    // a menu: the vendored widget opens its own panel.
    signal menuRequested(string id, rect ownerRect)

    readonly property bool vertical: edge === "left" || edge === "right"

    implicitWidth: root.vertical && root.railBar ? root.railBar.barSize : chip.implicitWidth
    implicitHeight: root.vertical ? chip.implicitHeight
        : (root.railBar ? root.railBar.barSize : chip.implicitHeight)

    WeatherPlugin.BarWidget {
        id: chip
        width: root.vertical ? parent.width : chip.implicitWidth
        height: root.vertical ? chip.implicitHeight : parent.height
        bar: root.railBar
        settings: ({})
    }
}
