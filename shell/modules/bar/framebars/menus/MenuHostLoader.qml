pragma ComponentBehavior: Bound

import QtQuick

// Forwards a menu widget to MenuWidgetHost and relays its close request. The
// type resolves as a sibling of this file; a url Loader cannot, because a
// component loaded that way loses its implicit directory siblings here.
Item {
    id: host

    property var widget: null
    property real scale: 1
    property bool open: false
    property int depth: 0
    property bool incubate: false
    readonly property bool contentReady: inner.loaded

    signal requestClose()

    implicitWidth: inner.implicitWidth
    implicitHeight: inner.implicitHeight
    height: implicitHeight

    MenuWidgetHost {
        id: inner
        width: host.width
        widgetId: (typeof host.widget === "string") ? host.widget
            : (host.widget && host.widget.id ? host.widget.id : "")
        widgetData: (typeof host.widget === "object") ? host.widget : null
        scale: host.scale
        open: host.open
        depth: host.depth
        incubate: host.incubate
        onRequestClose: host.requestClose()
    }
}
