pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../components"
import "../../../../services"

// The status strip: dictation, screen recording, reminders, night light, DND,
// stay-awake and screen-text capture, in the reference bar's order. A state
// chip stays on the bar at low opacity when it is off and lights up when it is
// on; the OCR chip is an action and is always at full ink.
Item {
    id: root

    required property string edge
    required property real scale
    // The reference bar reveals its quiet indicators while the pointer is on
    // the bar; the flag is published per monitor by the rail that owns the
    // pointer handler.
    readonly property bool barHovered: {
        const st = ShellState.forActive();
        return root.localHover || (st ? st.barHovered === true : false);
    }
    property bool localHover: false

    HoverHandler {
        onHoveredChanged: root.localHover = hovered
    }
    signal actionRequested(string id)

    // Pending reminders, read from the reminder CLI.
    property int reminderCount: 0
    property string tipText: ""
    property real tipX: 0

    // The reference bar keeps each status flag in a 21px slot regardless of
    // the band's thickness; the parity scale would shrink these to nothing.
    readonly property real chip: 21
    readonly property real glyph: 15

    implicitWidth: strip.implicitWidth
    implicitHeight: strip.implicitHeight

    function activate(id) {
        switch (id) {
        case "dnd":
            Flags.dnd = !Flags.dnd;
            break;
        case "keep-awake":
            Flags.keepAwake = !Flags.keepAwake;
            break;
        case "nightlight":
            Nightlight.toggle();
            break;
        case "recording":
            if (Recorder.active)
                Recorder.stop();
            break;
        case "reminder":
            Quickshell.execDetached(["kestrel-menu", "toggle", "reminders"]);
            break;
        case "dictation":
            Quickshell.execDetached(["hyprctl", "dispatch", "global:dictationToggle"]);
            break;
        case "ocr":
            Quickshell.execDetached(["kestrel-capture-text"]);
            break;
        }
    }

    function readReminders(text) {
        try {
            const data = JSON.parse(String(text || "{}"));
            root.reminderCount = Number(data.count || 0);
        } catch (e) {
            // Keep the last count.
        }
    }

    Process {
        id: reminders
        command: ["kestrel-reminder", "show", "--json"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.readReminders(text)
        }
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!reminders.running) reminders.running = true
    }

    readonly property var entries: [
        { id: "dictation", label: "Dictation", icon: "microphone-sensitivity-high", on: false },
        { id: "recording", label: "Screen recording", icon: "record", on: Recorder.active },
        { id: "reminder", label: "Reminders", icon: "notification", on: root.reminderCount > 0 },
        { id: "nightlight", label: "Night light", icon: "nightlight", on: Nightlight.on },
        { id: "dnd", label: "Do not disturb", icon: "notification-disabled", on: Flags.dnd },
        { id: "keep-awake", label: "Keep awake", icon: "eye", on: Flags.keepAwake },
        { id: "ocr", label: "Capture text", icon: "screenshot-monitor", on: true, action: true, pinned: true }
    ]

    readonly property var orderedEntries: root.entries.filter(function (e) { return e.on !== true && e.pinned !== true })
        .concat(root.entries.filter(function (e) { return e.on === true || e.pinned === true }))

    Row {
        id: strip
        spacing: 2 * root.scale

        Repeater {
            model: root.orderedEntries

            Item {
                id: chipItem
                required property var modelData

                width: root.chip
                height: root.chip

                // Ink, not accent: these are status flags, and they only speak
                // while the bar is in use. The slot is always held, so revealing
                // them never shifts the clock beside them; only the ink appears.
                SymbolIcon {
                    anchors.centerIn: parent
                    name: chipItem.modelData.icon
                    size: root.glyph
                    color: Theme.onSurface
                    opacity: (chipItem.modelData.on || chipItem.modelData.pinned) ? 1 : (root.barHovered ? 0.45 : 0)
                }

                MouseArea {
                    id: chipPress
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: {
                        const p = chipItem.mapToItem(root, 0, 0);
                        root.tipText = chipItem.modelData.label || "";
                        root.tipX = p.x + chipItem.width / 2;
                    }
                    onExited: root.tipText = ""
                    onClicked: root.activate(chipItem.modelData.id)
                }
            }
        }
    }

    // Tooltip below the band: the frame window spans the output, so it paints
    // outside the rail even though only the rail takes input.
    Rectangle {
        visible: root.tipText.length > 0
        x: Math.max(4, Math.min(root.width - width - 4, root.tipX - width / 2))
        y: root.height + 6
        width: tipLabel.implicitWidth + 14
        height: tipLabel.implicitHeight + 8
        radius: 6
        color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.96)
        border.width: 1
        border.color: Qt.rgba(Theme.onSurface.r, Theme.onSurface.g, Theme.onSurface.b, 0.12)

        Text {
            id: tipLabel
            anchors.centerIn: parent
            text: root.tipText
            color: Theme.onSurface
            font.family: Theme.fontPrimary
            font.pixelSize: 10
        }
    }
}
