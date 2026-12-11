pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Kestrel memory bridge, shell side.
//
// The shell's cold heap is paged out to zram while the session is dark (locked
// or displays off), so an idle desktop gives RAM back without losing a single
// feature: the pages fault back in when the screen comes on. Reclaim has to
// happen in-process, which is why this calls Quickshell.reclaimMemory() rather
// than asking a daemon.
Singleton {
    id: root

    // Deep idle only. While anything is visible a page-out would show as a
    // hitch on the next animation, and video playback keeps large textures
    // warm enough that paging them costs more than it saves.
    readonly property bool eligible: Presence.dark && !Media.playing

    property int reclaims: 0
    property real reclaimedMb: 0
    property bool requestWritten: false

    function reclaim(reason, force) {
        if (!force && !root.eligible)
            return 0;

        // Older quickshell builds have no memory bridge; the shell must keep
        // running against them instead of throwing on every idle.
        if (typeof Quickshell.reclaimMemory !== "function")
            return 0;

        // Ask the compositor to page its own heap out; it cannot be reached
        // from here, and a control file is the agreed channel. Write it once
        // per session; the compositor polls/triggers off its presence.
        if (!root.requestWritten) {
            root.requestWritten = true;
            Quickshell.execDetached(["sh", "-c",
                "mkdir -p \"$XDG_RUNTIME_DIR/kestrel\" && : > \"$XDG_RUNTIME_DIR/kestrel/reclaim-request\""]);
        }

        gc();
        const bytes = Quickshell.reclaimMemory();
        if (bytes > 0) {
            root.reclaims++;
            root.reclaimedMb += bytes / 1048576;
            Quickshell.trimMemory();
        }
        return bytes;
    }

    // Coming back from dark, the first frame after wake is the one that would
    // show a stall, so the pass runs a little after the session goes dark.
    Timer {
        interval: 45000
        running: root.eligible
        onTriggered: root.reclaim("dark")
    }

    // Keep a long cadence for a session that stays dark all night: a second
    // pass catches whatever the first one faulted back in.
    Timer {
        interval: 600000
        repeat: true
        running: root.eligible
        onTriggered: root.reclaim("dark-interval")
    }
}
