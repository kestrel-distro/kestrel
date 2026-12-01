pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../../../Ryoku/Ui/Singletons"

// The Kestrel mark at the head of the bar. It draws the shipped bird, tinted
// with the theme accent, and opens the launcher when clicked.
Item {
    id: root

    required property string edge
    required property real scale

    readonly property real markPx: 40 * scale

    implicitWidth: markPx + 6 * scale
    implicitHeight: markPx + 6 * scale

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
