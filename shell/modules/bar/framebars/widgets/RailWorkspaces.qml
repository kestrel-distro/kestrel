pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../services"

// Workspace numbers, read the way the host bar reads them: 1..5 always shown,
// any live workspace up to 10 appended, the focused one filled with the accent,
// occupied ones at full ink and empty ones dimmed. Click focuses.
//
// State normally comes from kestrel-workspace-bridge (one socket2
// subscription, no forks). The hyprctl poll below is only the fallback
// for a session where the bridge is not running.
Item {
    id: root

    required property string edge
    required property real scale

    readonly property bool horizontal: edge === "top" || edge === "bottom"
    // The host can hand over a scale that is not a number yet; an unguarded
    // multiplication makes every chip zero-width and the row collapses.
    readonly property real factor: (typeof scale === "number" && scale > 0) ? scale : 1

    property int focusedId: -1
    property var occupiedIds: []

    readonly property var numbers: {
        const ids = [1, 2, 3, 4, 5];
        for (let i = 0; i < root.occupiedIds.length; ++i) {
            const id = Number(root.occupiedIds[i]);
            if (id > 0 && id <= 10 && ids.indexOf(id) < 0)
                ids.push(id);
        }
        ids.sort((a, b) => a - b);
        return ids;
    }

    function occupied(id) {
        return root.occupiedIds.indexOf(id) >= 0;
    }

    function focus(id) {
        // The session dispatches through Hyprland's Lua bridge, the same
        // call the host bar makes.
        if (bridge.connected) {
            bridge.write(JSON.stringify({ focus: id }) + "\n");
            bridge.flush();
            return;
        }
        focusProc.command = ["hyprctl", "dispatch",
            "hl.dsp.focus({ workspace = \"" + id + "\" })"];
        focusProc.running = true;
    }

    function readFocus(text) {
        try {
            const active = JSON.parse(String(text || "{}"));
            if (active && active.id !== undefined)
                root.focusedId = Number(active.id);
        } catch (e) {
            // A malformed frame keeps the last good state.
        }
    }

    function readWorkspaces(text) {
        try {
            const data = JSON.parse(String(text || "[]"));
            const occupied = [];
            for (const w of data) {
                if (w && w.windows > 0 && w.id > 0)
                    occupied.push(w.id);
            }
            root.occupiedIds = occupied;
        } catch (e) {
            // A malformed frame keeps the last good state.
        }
    }

    implicitWidth: strip.implicitWidth
    implicitHeight: strip.implicitHeight

    Process {
        id: reader
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readFocus(text)
        }
    }

    Process {
        id: lister
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readWorkspaces(text)
        }
    }

    Process { id: focusProc }

    Socket {
        id: bridge
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/kestrel-workspace.sock"
        connected: true
        parser: SplitParser {
            onRead: message => {
                try {
                    const s = JSON.parse(message);
                    if (s.focused !== undefined)
                        root.focusedId = Number(s.focused);
                    if (Array.isArray(s.occupied))
                        root.occupiedIds = s.occupied.map(Number);
                } catch (e) { /* malformed frame keeps the last good state */ }
            }
        }
    }

    Timer {
        interval: 1000
        running: !bridge.connected
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!reader.running)
                reader.running = true;
            if (!lister.running)
                lister.running = true;
        }
    }

    Row {
        id: strip
        spacing: 2

        Repeater {
            model: root.numbers

            Item {
                id: chip

                required property int modelData

                readonly property bool isFocused: root.focusedId === modelData
                readonly property bool isOccupied: root.occupied(modelData)
                readonly property real size: 17

                width: size
                height: size
                implicitWidth: size
                implicitHeight: size

                Rectangle {
                    anchors.centerIn: parent
                    width: chip.size
                    height: chip.size
                    radius: width / 2
                    color: chip.isFocused ? Theme.primary
                        : chip.isOccupied ? Qt.rgba(Theme.onSurface.r, Theme.onSurface.g, Theme.onSurface.b, 0.10)
                        : "transparent"
                }

                Text {
                    anchors.centerIn: parent
                    text: String(chip.modelData === 10 ? 0 : chip.modelData)
                    color: chip.isFocused ? Theme.onPrimary
                        : chip.isOccupied ? Theme.onSurface : Theme.onSurfaceVariant
                    opacity: chip.isFocused || chip.isOccupied ? 1 : 0.6
                    font.family: Theme.fontPrimary
                    font.pixelSize: 10
                    font.weight: chip.isFocused ? Font.DemiBold : Font.Normal
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.focus(chip.modelData)
                }
            }
        }
    }
}
