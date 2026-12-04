pragma Singleton

import QtQuick

// Flat hairline descriptions for the menu card. The reference carried gradient
// and per-side specs; the Kestrel menu draws one uniform stroke, so these
// helpers answer the same questions with a single width and colour.
QtObject {
    function none() {
        return { color: "transparent", gradient: null,
                 widths: { top: 0, right: 0, bottom: 0, left: 0 } };
    }

    // One-colour, one-width description. The reference menu exposed this as
    // the shorthand every surface used; the Kestrel stub only had the verbose
    // form, so a ConfirmDialog calling flat() threw and the menu never opened.
    function flat(color, width) {
        const w = Math.max(0, Math.round(Number(width) || 0));
        return { color: color, gradient: null,
                 widths: { top: w, right: w, bottom: w, left: w } };
    }

    function surfaceSpec(section, role, color, width) {
        const w = Math.max(0, Math.round(Number(width) || 0));
        return { color: color, gradient: null,
                 widths: { top: w, right: w, bottom: w, left: w } };
    }

    function top(spec) { return spec && spec.widths ? Number(spec.widths.top || 0) : 0; }
    function right(spec) { return spec && spec.widths ? Number(spec.widths.right || 0) : 0; }
    function bottom(spec) { return spec && spec.widths ? Number(spec.widths.bottom || 0) : 0; }
    function left(spec) { return spec && spec.widths ? Number(spec.widths.left || 0) : 0; }
    function color(spec) { return spec && spec.color ? spec.color : "transparent"; }
    function uniformWidth(spec) { return Math.max(top(spec), right(spec), bottom(spec), left(spec)); }
    function canUseNative(spec) { return true; }
    function needsOverlay(spec) { return false; }
}
