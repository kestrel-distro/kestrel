pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../services"

// Current temperature. The daemon-backed service wins when it has a reading;
// otherwise the chip asks wttr.in for a one-line temperature, so the bar is not
// permanently empty on a session without the weather daemon.
Item {
    id: root

    required property string edge
    required property real scale
    signal menuRequested(string id, rect ownerRect)

    property string fetched: ""

    readonly property bool fromService: Weather.available && String(Weather.temp).length > 0
    readonly property string text: root.fromService ? String(Weather.temp) : root.fetched
    readonly property bool selfShown: root.text.length > 0

    function readTemp(raw) {
        const value = String(raw || "").trim();
        if (value.length > 0 && value.length < 12)
            root.fetched = value;
    }

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    Process {
        id: fetch
        command: ["curl", "-fsS", "--max-time", "8", "https://wttr.in/?format=%t"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readTemp(text)
        }
    }

    Timer {
        interval: 1200000
        running: !root.fromService
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!fetch.running) fetch.running = true
    }

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: "weather-clear-day"
        label: root.text
        onClicked: root.menuRequested("weather", Qt.rect(0, 0, btn.width, btn.height))
    }
}
