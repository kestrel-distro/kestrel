import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Wayland

// Kestrel's own launcher surface: a plain search field over the XDG desktop
// entries. It deliberately imports nothing from the vendored module tree, so it
// loads even when those module directories cannot be resolved.
Scope {
    id: root

    property bool shown: false
    property string mon: ""
    property string query: ""
    property int cursor: 0

    function show(targetMon) {
        mon = (targetMon && targetMon.length > 0) ? targetMon
            : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "");
        query = "";
        cursor = 0;
        shown = true;
        field.forceActiveFocus();
    }

    function hide() {
        shown = false;
    }

    function launch(entry) {
        if (!entry)
            return;
        hide();
        entry.execute();
    }

    readonly property var all: DesktopEntries.applications.values

    readonly property var results: {
        var q = root.query.trim().toLowerCase();
        var out = [];
        var seen = ({});
        for (var i = 0; i < root.all.length; i++) {
            var e = root.all[i];
            if (e.noDisplay || seen[e.name])
                continue;
            seen[e.name] = true;
            if (q === "" || e.name.toLowerCase().indexOf(q) !== -1
                || (e.genericName && e.genericName.toLowerCase().indexOf(q) !== -1))
                out.push(e);
        }
        out.sort(function (a, b) { return a.name.localeCompare(b.name); });
        return out.slice(0, 40);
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
        WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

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
                    placeholderText: "Search applications"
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
                    Keys.onDownPressed: root.cursor = Math.min(root.cursor + 1, root.results.length - 1)
                    Keys.onUpPressed: root.cursor = Math.max(root.cursor - 1, 0)
                    Keys.onReturnPressed: root.launch(root.results[root.cursor])
                    Keys.onEnterPressed: root.launch(root.results[root.cursor])
                    Keys.onEscapePressed: root.hide()
                }

                ListView {
                    width: parent.width
                    height: parent.height - field.height - parent.spacing
                    clip: true
                    model: root.results
                    currentIndex: root.cursor
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        height: 40
                        radius: 8
                        color: index === root.cursor ? "#16222b" : "transparent"

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            spacing: 10
                            Image {
                                width: 24
                                height: 24
                                source: modelData.icon ? (modelData.icon.length > 0 && modelData.icon[0] === "/"
                                    ? "file://" + modelData.icon : "") : ""
                                visible: source !== ""
                            }
                            Text {
                                text: modelData.name
                                color: index === root.cursor ? "#eaf3f9" : "#b9c8d2"
                                font.pixelSize: 16
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.launch(modelData)
                        }
                    }
                }
            }
        }
    }
}
