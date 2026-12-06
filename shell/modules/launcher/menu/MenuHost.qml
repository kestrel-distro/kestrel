import QtQuick
import Quickshell
import Quickshell.Io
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

    // CLIs hand the menu a request file (dmenu select/input) before asking the
    // surface to open; the surface reads it here and clears it, so a plain
    // open still lands on the root menu.
    FileView {
        id: requestFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/kestrel/menu-request.json"
        watchChanges: true
    }

    // FileView loads asynchronously, so the first read after activation is
    // usually empty; the request is honoured once the file has loaded.
    property bool pendingOpen: false

    // A plain open (super+D, the bar logo) writes no request file, so its read
    // fails: that is a settled empty request, not a pending one. Without this
    // flag the open waited for onLoadedChanged, which never fires for a file
    // that does not exist, and the mapped surface sat invisible forever.
    property bool requestAbsent: false

    function openRequested() {
        if (!root.pendingOpen)
            return;
        const text = String(requestFile.text() || "").trim();
        if (text.length === 0 && !requestFile.loaded && !root.requestAbsent)
            return;
        root.pendingOpen = false;
        if (text.length > 0 && text.charAt(0) === "{") {
            menu.open(text);
            requestFile.setText("");
            return;
        }
        menu.open('{"menu":"root"}');
    }

    Connections {
        target: requestFile
        function onLoadedChanged() { root.openRequested() }
        // A second request while the surface is already open (a CLI handing the
        // menu a new list) fills the same card instead of being dropped.
        function onTextChanged() {
            if (!root.active)
                return;
            const text = String(requestFile.text() || "").trim();
            if (text.length > 0 && text.charAt(0) === "{") {
                menu.open(text);
                requestFile.setText("");
            }
        }
        // The absent request file fails its read instead of loading: resume
        // the open from there, exactly as a loaded-empty file would.
        function onLoadFailed() {
            root.requestAbsent = true;
            root.openRequested();
        }
    }

    onActiveChanged: {
        if (root.active) {
            root.pendingOpen = true;
            root.requestAbsent = false;
            requestFile.reload();
            root.openRequested();
        } else {
            root.pendingOpen = false;
            root.requestAbsent = false;
            menu.close();
        }
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: root.requestClose()
    }
}
