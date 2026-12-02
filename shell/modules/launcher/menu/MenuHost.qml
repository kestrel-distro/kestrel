import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../../services"
import "../../../Ryoku/Ui/Singletons"

// The menu's surface: one full-screen overlay layer per monitor, opened by the
// launcher surface id. It exists so the menu card can be the same paper as the
// bar and the calendar without a second window per popup.
PanelWindow {
    id: root

    required property var modelData
    property bool active: false
    signal requestClose()

    readonly property real us: Tokens.uiScaleFor(modelData ? modelData.name : "")
    readonly property int barHeight: {
        const rail = Config.frameBars && Config.frameBars.rails ? Config.frameBars.rails.top : null;
        return Math.round(((rail && rail.size) ? rail.size : 26) * root.us);
    }

    screen: modelData
    visible: active
    color: "transparent"
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "kestrel-menu"

    // An open menu owns the whole screen: click-out closes it, and the card
    // swallows clicks that land on it.
    mask: active ? fullRegion : emptyRegion
    Region { id: fullRegion; width: root.width; height: root.height }
    Region { id: emptyRegion }

    AppLibrary { id: appLib }

    // The menu asks its host for the bar (to know where it drops from) and the
    // app library. Both live here.
    readonly property QtObject hostShell: QtObject {
        property var bar: barStub
        property var appLibrary: appLib
    }

    Item {
        id: barStub
        width: root.width
        height: root.barHeight
    }

    Menu {
        id: menu
        anchors.fill: parent
        shell: root.hostShell
        hostWidth: root.width
        hostHeight: root.height
    }

    onActiveChanged: {
        if (root.active)
            menu.open('{"menu":"root"}');
        else
            menu.close();
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: root.requestClose()
    }
}
