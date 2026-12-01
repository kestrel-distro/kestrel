pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Workspace numbers, read the way the host bar reads them: 1..5 always shown,
// any live workspace up to 10 appended, the focused one filled with the accent,
// occupied ones at full ink and empty ones dimmed. Click focuses.
//
// State comes straight from `hyprctl`, polled once a second: the shell's own
// workspace bridge is socket-fed and reports nothing on a session without that
// daemon, which left every numeral unlit.
Item {
    id: root

    required property string edge
    required property real scale

    readonly property bool horizontal: edge === "top" || edge === "bottom"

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

    Timer {
        interval: 1000
        running: true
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
        spacing: 2 * root.scale

        Repeater {
            model: root.numbers

            RailButton {
                required property int modelData

                readonly property bool isFocused: root.focusedId === modelData
                readonly property bool isOccupied: root.occupied(modelData)

                edge: root.edge
                scale: root.scale
                label: String(modelData === 10 ? 0 : modelData)
                iconSize: 0
                active: isFocused
                opacity: isFocused || isOccupied ? 1 : 0.5
                onClicked: root.focus(modelData)
            }
        }
    }
}
