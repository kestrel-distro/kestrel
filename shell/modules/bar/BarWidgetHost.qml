pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../Ryoku/FrameBars"
import "framebars/widgets"
import "../../services"
import qs.Commons

// Maps a catalogue id to its Rail* component and forwards the widget's intents
// (menu open, bar action) up to the frame. A self-hiding widget collapses the
// host to nothing so its zone leaves no gap.
Item {
    id: root

    property string widgetId: ""
    required property string edge
    required property real scale
    // space the zone leaves this widget's group (RailZone pushes the binding);
    // only the dock consumes it, to shrink on rails too short for every zone.
    property real zoneAvail: -1
    signal menuRequested(string id, rect ownerRect)
    signal actionRequested(string id)

    // The strip the chips and their popups live on, in the rail's own units.
    readonly property real railStrip: {
        const rails = Config.normalizedFrameBars.rails;
        const rail = rails ? rails[root.edge] : null;
        const base = rail && rail.size ? rail.size
            : (root.edge === "left" || root.edge === "right" ? 48 : 26);
        return base * root.scale;
    }

    // The bar object the vendored panel widgets are written against. The
    // reference bar injects its own Bar instance into every widget slot; the
    // rail answers the same contract from its own geometry, so those widgets
    // run here unmodified: each chip anchors its popup to itself and reads
    // its colors and fonts from this scope.
    readonly property QtObject railBar: QtObject {
        property string position: root.edge
        property bool vertical: root.edge === "left" || root.edge === "right"
        property real barSize: root.railStrip
        property color foreground: Color.foreground
        property color barForeground: Color.foreground
        property string fontFamily: Style.fontFamily
        property var activePopout: null
        property var clickTargets: []
        property bool centerHoverRevealSuppressed: false
        // Click-target and tooltip plumbing, copied from the reference bar's
        // own implementations: the vendored buttons call these on every press
        // and hover, so the scope must answer with the same shapes.
        function registerClickTarget(target) {
            if (!target || clickTargets.indexOf(target) !== -1) return
            var next = clickTargets.slice()
            next.push(target)
            clickTargets = next
        }
        function unregisterClickTarget(target) {
            var next = clickTargets.filter(function(item) { return item !== target })
            clickTargets = next
        }
        function showTooltip(target, text) {}
        function hideTooltip(target) {}
        // One popout at a time, like the reference bar: a chip opening its
        // panel closes whichever panel owned the popout before it.
        function requestPopout(owner) {
            if (activePopout === owner) return
            if (activePopout) {
                if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
                else if ("close" in activePopout) activePopout.close()
            }
            activePopout = owner
        }
        function releasePopout(owner) { if (activePopout === owner) activePopout = null }
        function targetBelongsToWindow() { return true }
        function setCenterHoverRevealSuppressed(value) { centerHoverRevealSuppressed = value }
        function switchPanelFrom() { return false }
        function run(command) { if (command) Quickshell.execDetached(["sh", "-c", String(command)]) }
    }

    readonly property bool loaded: widgetLoader.item !== null
    // The item's own implicitWidth is already 0 when it self-hides (a widget
    // gates on its own condition, never on `visible`, which ancestors pull to
    // false while the bar is collapsed). Hiding a zero-width host lets the zone
    // skip it entirely, so a self-hidden widget leaves no gap.
    implicitWidth: widgetLoader.item ? widgetLoader.item.implicitWidth : 0
    implicitHeight: widgetLoader.item ? widgetLoader.item.implicitHeight : 0
    // A Row does not size its children: it lays them out at their `width`. With
    // only implicit sizes set here every host kept the Item default of 0x0, so
    // the Loader centred itself on a point and no rail widget was ever drawn.
    width: implicitWidth
    height: implicitHeight
    visible: widgetLoader.item ? widgetLoader.item.implicitWidth > 0 : false

    function componentFor(id) {
        switch (id) {
        case "logo": return logoComponent;
        case "cpu": return cpuComponent;
        case "display": return displayComponent;
        case "ocr": return ocrComponent;
        case "keyboard": return keyboardComponent;
        case "updates": return updatesComponent;
        case "weather": return weatherComponent;
        case "indicators": return indicatorsComponent;
        case "dnd":
        case "keep-awake":
        case "nightlight":
        case "game-mode":
        case "recording":
        case "reminder": return indicatorComponent;
        case "clock": return clockComponent;
        case "workspaces": return workspacesComponent;
        case "tray": return trayComponent;
        case "quick-settings": return quickSettingsComponent;
        case "dock": return dockComponent;
        case "music": return musicComponent;
        case "sysmon": return sysmonComponent;
        case "vpn": return vpnComponent;
        case "audio-input":
        case "audio-output":
        case "battery":
        case "bluetooth":
        case "network":
        case "notifications": return statusComponent;
        case "lock":
        case "logout":
        case "shutdown": return actionComponent;
        default:
            if (BarCatalog.entry(id)) console.error("frame bars: no host component for " + id);
            return null;
        }
    }


    Loader {
        id: widgetLoader
        anchors.centerIn: parent
        sourceComponent: root.componentFor(root.widgetId)
    }
    Connections {
        target: widgetLoader.item
        ignoreUnknownSignals: true
        function onMenuRequested(id, ownerRect) {
            const topLeft = widgetLoader.item.mapToGlobal(ownerRect.x, ownerRect.y);
            root.menuRequested(id, { x: topLeft.x, y: topLeft.y, width: ownerRect.width, height: ownerRect.height });
        }
        function onActionRequested(id) { root.actionRequested(id); }
    }

    Component { id: logoComponent; RailLogo { edge: root.edge; scale: root.scale } }
    Component { id: cpuComponent; RailCpu { edge: root.edge; scale: root.scale } }
    Component { id: displayComponent; RailDisplay { edge: root.edge; scale: root.scale; railBar: root.railBar; onMenuRequested: (id, r) => root.menuRequested(id, r) } }
    Component { id: ocrComponent; RailOcr { edge: root.edge; scale: root.scale } }
    Component { id: keyboardComponent; RailKeyboard { edge: root.edge; scale: root.scale } }
    Component { id: updatesComponent; RailUpdates { edge: root.edge; scale: root.scale } }
    Component { id: weatherComponent; RailWeather { edge: root.edge; scale: root.scale; railBar: root.railBar; onMenuRequested: (id, r) => root.menuRequested(id, r) } }
    Component { id: indicatorComponent; RailIndicator { edge: root.edge; scale: root.scale; indicatorId: root.widgetId } }
    Component {
        id: indicatorsComponent
        RailIndicators { edge: root.edge; scale: root.scale }
    }

    Component { id: clockComponent; RailClock { edge: root.edge; scale: root.scale; railBar: root.railBar; onMenuRequested: (id, r) => root.menuRequested(id, r) } }
    Component { id: workspacesComponent; RailWorkspaces { edge: root.edge; scale: root.scale } }
    Component { id: trayComponent; RailTray { edge: root.edge; scale: root.scale } }
    Component { id: quickSettingsComponent; RailQuickSettings { edge: root.edge; scale: root.scale } }
    Component {
        id: dockComponent
        RailDock {
            edge: root.edge
            scale: root.scale
            clients: Dock.clients
            activeClass: Dock.activeClass
            maxExtent: root.zoneAvail
            onActivate: className => Dock.activate(className)
        }
    }
    Component { id: statusComponent; RailStatus { edge: root.edge; scale: root.scale; statusId: root.widgetId } }
    Component { id: musicComponent; RailMusic { edge: root.edge; scale: root.scale } }
    Component { id: sysmonComponent; RailSysmon { edge: root.edge; scale: root.scale } }
    Component { id: vpnComponent; RailVpn { edge: root.edge; scale: root.scale; active: true } }
    Component { id: actionComponent; RailAction { edge: root.edge; scale: root.scale; actionId: root.widgetId } }
}
