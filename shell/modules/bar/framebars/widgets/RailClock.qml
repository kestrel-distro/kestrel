pragma ComponentBehavior: Bound

import QtQuick
import "../../../../services"
import "../../barstyles/nomarchy/plugins/panels/clock" as ClockPlugin

// The rail's clock chip is the vendored clock plugin widget — the same code
// the reference bar mounts, unmodified. The widget owns its calendar: the
// click toggles the panel, which anchors to this chip; the rail supplies the
// bar scope the plugin is written against (BarWidgetHost.railBar).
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

    ClockPlugin.BarWidget {
        id: chip
        width: root.vertical ? parent.width : chip.implicitWidth
        height: root.vertical ? chip.implicitHeight : parent.height
        bar: root.railBar
        // The chip keeps the session's clock format; right-click still walks
        // the widget's own format ring.
        settings: {
            const format = String(Config.barClockFormat || "").trim();
            return format.length > 0 ? { format: format } : ({});
        }
    }
}
