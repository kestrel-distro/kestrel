pragma Singleton

import QtQuick

// Which rail the pointer is over. The frame rail owns the only reliable hover
// handler in the bar, so it publishes here and widgets read it: a widget cannot
// see a sibling's HoverHandler, and a handler on the whole overlay would fire
// anywhere on screen.
QtObject {
    id: root

    property var edges: ({})

    function setEdge(edge, on) {
        const next = ({});
        for (const k in root.edges)
            next[k] = root.edges[k];
        next[edge] = on === true;
        root.edges = next;
    }

    function isHovered(edge) {
        return root.edges[edge] === true;
    }
}
