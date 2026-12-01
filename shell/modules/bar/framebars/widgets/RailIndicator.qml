pragma ComponentBehavior: Bound

import QtQuick
import "../../../../services"

// One status flag on the rail, silent unless it is on: DND, keep-awake,
// night light and game mode each own an id. Flags only, no click: a bar that
// changes silently must not also swallow clicks.
Item {
    id: root

    required property string edge
    required property real scale
    required property string indicatorId

    readonly property bool on: {
        switch (indicatorId) {
        case "dnd": return Toggles.dnd;
        case "keep-awake": return Toggles.keepAwake;
        case "nightlight": return Toggles.nightOn;
        case "game-mode": return Toggles.gameMode;
        case "recording": return Recorder.active;
        default: return false;
        }
    }
    readonly property string glyph: {
        switch (indicatorId) {
        case "dnd": return "notification-disabled";
        case "keep-awake": return "eye";
        case "nightlight": return "nightlight";
        case "game-mode": return "video-display";
        case "recording": return "record";
        default: return "";
        }
    }

    visible: root.on
    implicitWidth: root.on ? btn.implicitWidth : 0
    implicitHeight: root.on ? btn.implicitHeight : 0

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: root.glyph
        interactive: false
    }
}
