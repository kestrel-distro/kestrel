pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../services"

// The active keyboard layout, upper-cased the way a bar chip reads. Read from
// the compositor's own device list: the shell's layout bridge needs a daemon
// this image does not run, and a chip that never appears is worse than none.
Item {
    id: root

    required property string edge
    required property real scale

    property string layout: ""

    readonly property bool selfShown: root.layout.length > 0

    function readDevices(text) {
        try {
            const data = JSON.parse(String(text || "{}"));
            const keyboards = data.keyboards || [];
            const main = keyboards.find(k => k.main === true) || keyboards[0];
            root.layout = main ? String(main.active_keymap || main.layout || "").split(",")[0].toUpperCase() : "";
        } catch (e) {
            // Keep the last good layout.
        }
    }

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    Process {
        id: devices
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readDevices(text)
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!devices.running) devices.running = true
    }

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "input-keyboard"
        label: root.layout
        interactive: false
    }
}
