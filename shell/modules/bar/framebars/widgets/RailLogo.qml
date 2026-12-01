pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
// Theme lives in services, not in Ryoku.Ui.Singletons: importing only the
// Ryoku singletons left `Theme` unresolved, so this component failed to load
// and the whole logo zone quietly disappeared.
import "../../../../services"

// The Kestrel mark at the head of the bar. It draws the shipped bird, tinted
// with the theme accent, and opens the launcher when clicked.
Item {
    id: root

    required property string edge
    required property real scale

    // The host passes the rail's scale; guard it so the widget never reports a
    // NaN width, which would drop the whole zone.
    readonly property real factor: (typeof scale === "number" && scale > 0) ? scale : 1
    readonly property real markPx: Math.max(14, 26 * factor)

    implicitWidth: markPx + 6 * factor
    implicitHeight: markPx + 6 * factor

    Image {
        id: bird
        anchors.centerIn: parent
        width: root.markPx
        height: root.markPx
        source: "file:///usr/share/kestrel/shell/assets/kestrel-logo-solid.png"
        fillMode: Image.PreserveAspectFit
        smooth: true
        visible: status === Image.Ready
    }

    Rectangle {
        anchors.centerIn: parent
        width: root.markPx
        height: root.markPx
        radius: width / 2
        color: Theme.primary
        visible: bird.status !== Image.Ready
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached(["kestrel-menu", "toggle", "root"])
    }
}
