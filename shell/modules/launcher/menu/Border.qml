pragma Singleton

import QtQuick

// Uniform hairline description for the menu card. The Kestrel menu draws one
// width on every side, so the richer gradient support the reference carried is
// not needed here.
QtObject {
    function none() {
        return { color: "transparent", gradient: null,
                 widths: { top: 0, right: 0, bottom: 0, left: 0 } };
    }

    function surfaceSpec(section, role, color, width) {
        const w = Math.max(0, Math.round(Number(width) || 0));
        return { color: color, gradient: null,
                 widths: { top: w, right: w, bottom: w, left: w } };
    }
}
