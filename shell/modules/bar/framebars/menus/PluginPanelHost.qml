pragma ComponentBehavior: Bound

import QtQuick

// Hosts one of the vendored omarchy plugin panels (the clock calendar, the
// climate overview, the display panel) inside the frame menu.
//
// Those panels are built for the nomarchy bar: they are a Panel with a
// KeyboardPanel popup window, and they read a `bar` object for geometry and an
// `anchorItem` to position themselves against. Inside the frame menu there is no
// such bar, so this item stands in for both: it supplies a bar stub, gives the
// panel the band's exact rect to draw in, and drives the open/close lifecycle.
Item {
    id: root

    required property real s
    required property bool open
    required property url panelSource
    property var widgetData: null

    implicitWidth: 400 * root.s
    // The vendored panels report their own measured height; until they do, fall
    // back to a band size. A NaN here once gave the menu a NaN height.
    implicitHeight: loader.item && loader.item.measuredHeight > 0
        ? Math.max(240 * root.s, loader.item.measuredHeight)
        : 520 * root.s

    QtObject {
        id: barStub
        property real barSize: 26
        property string position: "top"
        property color foreground: "#c8c8d4"
        property color barForeground: "#c8c8d4"
        property var activePopout: null
        property var clickTargets: []
        function requestPopout() {}
        function releasePopout() {}
        function targetBelongsToWindow() { return true }
    }

    Loader {
        id: loader
        anchors.fill: parent
        source: root.panelSource
        asynchronous: false

        onLoaded: {
            var p = loader.item
            if (!p)
                return;
            if ("bar" in p) p.bar = barStub
            if ("settings" in p) p.settings = root.widgetData || {}
            if ("anchorItem" in p) p.anchorItem = root
            if ("hostWidget" in p) p.hostWidget = root
            if (root.open && typeof p.open === "function")
                p.open();
        }

        onStatusChanged: if (status === Loader.Error)
            console.error("plugin panel failed to load: " + root.panelSource)
    }

    onOpenChanged: {
        if (!loader.item)
            return;
        if (root.open) {
            if (typeof loader.item.open === "function")
                loader.item.open();
        } else if (typeof loader.item.close === "function") {
            loader.item.close();
        }
    }
}
