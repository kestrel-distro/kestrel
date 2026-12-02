pragma Singleton

import QtQuick
import "../../../services"

// The menu's palette, read straight from the active theme. The bar, the
// calendar and this menu are one material: paper surface, accent hairline,
// ink text, accent on the selected row.
QtObject {
    id: root

    readonly property color foreground: Theme.onSurface
    readonly property color background: Theme.surface
    readonly property color accent: Theme.primary
    readonly property color urgent: Theme.error
    readonly property color muted: Theme.onSurfaceVariant

    readonly property QtObject menu: QtObject {
        property color background: root.background
        property color text: root.foreground
        property color border: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
        property color scrim: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.5)
        property color selectedBackground: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
        property color selectedText: root.accent
        property color selectedBorder: root.accent
    }
}
