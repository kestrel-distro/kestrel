pragma ComponentBehavior: Bound

import QtQuick

// Hosts one of the vendored omarchy plugin panels (the clock calendar, the
// climate overview) inside the frame menu. Those panels are content only: they
// expose a controller and expect a parent that owns the window, so this item
// gives them a width, a measured height and a scope to live in.
Item {
    id: root

    required property real s
    required property bool open
    required property url panelSource

    implicitWidth: 400 * root.s
    // The vendored panels are Panels: their implicitHeight comes from their
    // contentItem, which is undefined until the controller shows them. A NaN
    // here gave the band a NaN height and the Loader painted its raw fill.
    implicitHeight: loader.item && loader.item.measuredHeight > 0
        ? Math.max(240 * root.s, loader.item.measuredHeight)
        : 520 * root.s

    Loader {
        id: loader
        anchors.fill: parent
        source: root.panelSource
        asynchronous: false

        onStatusChanged: if (status === Loader.Error)
            console.error("plugin panel failed to load: " + root.panelSource)
    }

    onOpenChanged: {
        if (!loader.item)
            return;
        if (root.open && typeof loader.item.open === "function")
            loader.item.open();
        else if (!root.open && typeof loader.item.close === "function")
            loader.item.close();
    }

    Component.onCompleted: if (root.open && loader.item && typeof loader.item.open === "function")
        loader.item.open();
}
