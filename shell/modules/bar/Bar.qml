pragma ComponentBehavior: Bound

import QtQuick
import "../../services"

Item {
    id: bar

    required property real railScale
    required property var frameBars
    required property var style
    // Per-edge reveal baseline from the shared reveal model in shell.qml.
    required property var revealState

    signal menuRequested(string id, rect ownerRect)
    signal surfaceRequested(string id, rect ownerRect)
    signal actionRequested(string id)


    // A rail's drawn band thickness: its size when it is on and holds widgets,
    // else 0. Side rails inset by the top and bottom bands so they clear those
    // bands at the shared corners instead of overlapping their widgets.
    function bandOf(edge) {
        const r = bar.frameBars.rails[edge];
        if (!r || r.enabled !== true) return 0;
        const zs = edge === "top" || edge === "bottom" ? ["start", "center", "end"] : ["top", "center", "bottom"];
        let n = 0;
        for (const z of zs) n += (r[z] || []).length;
        return n > 0 ? r.size * bar.railScale : 0;
    }

    // A rail's drawn band thickness: its size when it is on and holds widgets,
    // else 0. Side rails inset by the top and bottom bands so they clear those
    // bands at the shared corners instead of overlapping their widgets.
    function bandOf(edge) {
        const r = bar.frameBars.rails[edge];
        if (!r || r.enabled !== true) return 0;
        const zs = edge === "top" || edge === "bottom" ? ["start", "center", "end"] : ["top", "center", "bottom"];
        let n = 0;
        for (const z of zs) n += (r[z] || []).length;
        return n > 0 ? r.size * bar.railScale : 0;
    }

    // Pointer inside a rail's band, per edge: widgets that only speak while the
    // bar is being used (the status flags) read this. The root item spans the
    // whole output, so each edge gets its own band-sized hover area.
    property var hoveredEdges: ({})
    function edgeHovered(edge) { return bar.hoveredEdges[edge] === true; }
    function setEdgeHovered(edge, on) {
        const next = ({});
        for (const k in bar.hoveredEdges) next[k] = bar.hoveredEdges[k];
        next[edge] = on;
        bar.hoveredEdges = next;
        console.log("BARHOVER", edge, on);
    }

    Repeater {
        model: ["top", "bottom", "left", "right"]
        Item {
            required property string modelData
            readonly property real band: bar.bandOf(modelData)
            visible: band > 0
            width: modelData === "top" || modelData === "bottom" ? bar.width : band
            height: modelData === "top" || modelData === "bottom" ? band : bar.height
            x: modelData === "right" ? bar.width - band : 0
            y: modelData === "bottom" ? bar.height - band : 0
            HoverHandler { onHoveredChanged: bar.setEdgeHovered(parent.modelData, hovered) }
        }
    }

    Repeater {
        model: ["top", "left", "bottom", "right"]

        FrameRail {
            required property string modelData
            edge: modelData
            revealed: bar.revealState ? bar.revealState[modelData] === true : false
            rail: bar.frameBars.rails[modelData]
            style: bar.style
            railScale: bar.railScale
            readonly property bool horiz: modelData === "top" || modelData === "bottom"
            leadInset: horiz ? 0 : bar.bandOf("top")
            tailInset: horiz ? 0 : bar.bandOf("bottom")
            delegate: Component {
                BarWidgetHost {
                    edge: modelData
                    barHovered: RailHover.isHovered(modelData)
                    // Fit the widget to the rail's band: a rail thinner than the
                    // 48px parity size scales its widgets down so the button and
                    // its hover highlight never overflow a small bar.
                    scale: bar.railScale * Math.min(1, bar.frameBars.rails[modelData].size / 48)
                    onMenuRequested: (id, ownerRect) => bar.menuRequested(id, ownerRect)
                    onActionRequested: id => bar.actionRequested(id)
                }
            }
            visible: rail.enabled
        }
    }
}
