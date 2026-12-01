import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Kestrel's launcher and menu surface. It imports nothing from the vendored
// module tree, so it loads even when those directories cannot be resolved. The
// same window serves two jobs: searching the desktop entries, and picking one
// option for a script that needs an answer (Kestrel's menu pipeline).
Scope {
    id: root

    property bool shown: false
    property string mon: ""
    property string query: ""
    property int cursor: 0

    // A menu request carries its own options and where to write the answer.
    property var menuPayload: null
    readonly property bool menuMode: menuPayload !== null
    readonly property var menuOptions: menuPayload ? (menuPayload.options || []) : []
    readonly property string prompt: menuMode
        ? (menuPayload.prompt || "Choose") : "Search applications"

    readonly property string requestPath:
        Quickshell.env("XDG_RUNTIME_DIR") + "/kestrel/menu-request.json"

    function show(targetMon) {
        mon = (targetMon && targetMon.length > 0) ? targetMon
            : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "");
        query = "";
        cursor = 0;
        menuPayload = null;
        shown = true;
        field.forceActiveFocus();
        // The request file is written just before this opens, so the cached
        // contents are stale by definition: reload and switch modes when it
        // arrives.
        requestView.reload();
    }

    function hide() {
        shown = false;
        menuPayload = null;
        Quickshell.execDetached(["rm", "-f", requestPath]);
    }

    function readMenuRequest() {
        var text = requestView.text() || "";
        if (text.trim().length === 0)
            return null;
        try {
            return JSON.parse(text);
        } catch (e) {
            return null;
        }
    }

    function launch(entry) {
        if (!entry)
            return;
        hide();
        entry.execute();
    }

    function choose(option) {
        var payload = menuPayload;
        if (!payload) {
            return;
        }
        var label = String(option).split("\t")[0];
        if (payload.selectionFile)
            Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" > \"$2\"", "kestrel", label, payload.selectionFile]);
        if (payload.doneFile)
            Quickshell.execDetached(["touch", payload.doneFile]);
        menuPayload = null;
        hide();
    }

    function activate(index) {
        var row = rows[index];
        if (!row)
            return;
        if (row.option !== undefined)
            choose(row.option);
        else
            launch(row.entry);
    }

    readonly property var entries: DesktopEntries.applications.values

    readonly property var rows: {
        if (menuMode) {
            var q = query.trim().toLowerCase();
            var out = [];
            for (var m = 0; m < menuOptions.length; m++) {
                var label = String(menuOptions[m]).split("\t")[0];
                if (q === "" || String(menuOptions[m]).toLowerCase().indexOf(q) !== -1)
                    out.push({ label: label, option: menuOptions[m] });
            }
            return out;
        }
        var needle = query.trim().toLowerCase();
        var list = [];
        var seen = ({});
        for (var i = 0; i < entries.length; i++) {
            var e = entries[i];
            if (e.noDisplay || seen[e.name])
                continue;
            seen[e.name] = true;
            if (needle === "" || e.name.toLowerCase().indexOf(needle) !== -1
                || (e.genericName && e.genericName.toLowerCase().indexOf(needle) !== -1))
                list.push({ label: e.name, entry: e });
        }
        list.sort(function (a, b) { return a.label.localeCompare(b.label); });
        return list.slice(0, 40);
    }

    FileView {
        id: requestView
        path: root.requestPath
        printErrors: false
        onLoaded: root.menuPayload = root.readMenuRequest()
        onFileChanged: reload()
    }

    PanelWindow {
        id: win
        visible: root.shown
        screen: Quickshell.screens.find(function (s) { return s.name === root.mon; }) ?? Quickshell.screens[0]
        anchors { top: true; left: true; right: true }
        margins { top: 90 }
        implicitWidth: 640
        implicitHeight: 420
        color: "transparent"
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Rectangle {
            anchors.centerIn: parent
            width: 620
            height: 400
            radius: 14
            color: "#101317"
            border.width: 1
            border.color: "#2a3a44"

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                TextField {
                    id: field
                    width: parent.width
                    placeholderText: root.prompt
                    text: root.query
                    color: "#dfe8ee"
                    placeholderTextColor: "#6b7c88"
                    font.pixelSize: 18
                    background: Rectangle {
                        radius: 8
                        color: "#0a0d11"
                        border.width: 1
                        border.color: "#243440"
                    }
                    onTextChanged: { root.query = text; root.cursor = 0; }
                    Keys.onDownPressed: root.cursor = Math.min(root.cursor + 1, root.rows.length - 1)
                    Keys.onUpPressed: root.cursor = Math.max(root.cursor - 1, 0)
                    Keys.onReturnPressed: root.activate(root.cursor)
                    Keys.onEnterPressed: root.activate(root.cursor)
                    Keys.onEscapePressed: root.hide()
                }

                ListView {
                    width: parent.width
                    height: parent.height - field.height - parent.spacing
                    clip: true
                    model: root.rows
                    currentIndex: root.cursor
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        height: 40
                        radius: 8
                        color: index === root.cursor ? "#16222b" : "transparent"

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: modelData.label
                            color: index === root.cursor ? "#eaf3f9" : "#b9c8d2"
                            font.pixelSize: 16
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.activate(index)
                        }
                    }
                }
            }
        }
    }
}
