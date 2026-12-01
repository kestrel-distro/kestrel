pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../services"

// Pending system updates. The daemon-backed service answers first; without that
// socket the chip falls back to `checkupdates` (pacman-contrib), which is what
// every Arch box already has. Silent when there is nothing to install.
Item {
    id: root

    required property string edge
    required property real scale

    property int count: 0
    readonly property bool selfShown: root.count > 0

    function useService() {
        if (Updates.available)
            root.count = Updates.pending;
    }

    function readCheckupdates(text) {
        const lines = String(text || "").split("\n").filter(l => l.trim().length > 0);
        // checkupdates prints "error: ..." when the db is locked or unavailable.
        const count = lines.filter(l => !/^(error|warning):/i.test(l)).length;
        root.count = count;
    }

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    Process {
        id: check
        command: ["checkupdates"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readCheckupdates(text)
        }
    }

    Timer {
        interval: 900000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!check.running)
                check.running = true;
        }
    }

    Connections {
        target: Updates
        function onFrameChanged() { root.useService(); }
    }

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "notification-alert"
        label: String(root.count)
        onClicked: Updates.check()
    }
}
