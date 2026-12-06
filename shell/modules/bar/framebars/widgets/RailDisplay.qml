pragma ComponentBehavior: Bound

import QtQuick
import "../../barstyles/nomarchy/plugins/panels/monitor" as MonitorPlugin

// The rail's display chip is the vendored monitor plugin's own bar-widget
// entry point — its manifest points barWidget at Panel.qml, which carries
// the glyph, the hover-wheel brightness and the panel. The same code the
// reference bar mounts, unmodified; the rail supplies the bar scope the
// plugin is written against (BarWidgetHost.railBar).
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

    MonitorPlugin.Panel {
        id: chip
        width: root.vertical ? parent.width : chip.implicitWidth
        height: root.vertical ? chip.implicitHeight : parent.height
        bar: root.railBar
        settings: ({})
    }
}
