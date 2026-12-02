pragma Singleton

import QtQuick
import "../../../services"

// Structural tokens for the Kestrel menu, shaped like the bar and the calendar:
// the same radius, hairline and mono type, and spacing that follows the session
// font scale. Colours live in ShellColors, which maps onto the theme palette.
QtObject {
    id: root

    readonly property real fontScale: {
        const configured = Number(Config.fontScale);
        return (isFinite(configured) && configured > 0) ? configured / 1.3 : 1;
    }

    readonly property int cornerRadius: Theme.radiusWidget
    readonly property int normalBorderWidth: Theme.borderWidth
    readonly property real gapsOut: 8

    function spaceReal(px) {
        const n = Number(px);
        if (!isFinite(n) || n <= 0)
            return 0;
        return n * root.fontScale;
    }

    function space(px) {
        const n = root.spaceReal(px);
        return n <= 0 ? 0 : Math.max(1, Math.round(n));
    }

    readonly property QtObject spacing: QtObject {
        readonly property int xxs: root.space(2)
        readonly property int xs: root.space(3)
        readonly property int sm: root.space(4)
        readonly property int md: root.space(6)
        readonly property int lg: root.space(8)
        readonly property int xl: root.space(12)
        readonly property int hairline: root.space(1)
        readonly property int controlPaddingY: root.space(6)
        readonly property int rowPaddingX: root.space(12)
        readonly property int panelPadding: root.space(18)
        readonly property int popupPadding: root.space(14)
    }

    readonly property QtObject font: QtObject {
        readonly property string family: Theme.fontPrimary
        readonly property string menuFamily: Theme.fontPrimary
        readonly property int displayLarge: Math.round(24 * root.fontScale)
        readonly property int heading: Math.round(16 * root.fontScale)
        readonly property int title: Math.round(14 * root.fontScale)
        readonly property int body: Math.round(12 * root.fontScale)
        readonly property int bodySmall: Math.round(11 * root.fontScale)
        readonly property int caption: Math.round(10 * root.fontScale)
        readonly property int iconLarge: Math.round(20 * root.fontScale)
    }
}
