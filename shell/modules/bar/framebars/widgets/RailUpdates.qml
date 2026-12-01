pragma ComponentBehavior: Bound

import QtQuick
import "../../../../services"

// Pending system updates. Present only when there is something to install, so
// silence means up to date.
Item {
    id: root

    required property string edge
    required property real scale

    readonly property bool selfShown: Updates.available && Updates.pending > 0

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "notification-alert"
        label: String(Updates.pending)
        onClicked: Updates.check()
    }
}
