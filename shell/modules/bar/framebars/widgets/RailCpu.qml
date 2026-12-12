pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../services"

// Live CPU load as a percentage, sampled from /proc/stat. Two samples are
// needed for a rate, so the first tick primes the counters and the readout shows
// "--" until the second.
Item {
    id: root

    required property string edge
    required property real scale

    property real lastTotal: -1
    property real lastIdle: 0
    property real load: -1

    readonly property string text: root.load < 0 ? "--" : Math.round(root.load) + "%"

    implicitWidth: btn.implicitWidth
    implicitHeight: btn.implicitHeight

    function sample(text) {
        const line = String(text || "").split("\n")[0].trim();
        if (!line.startsWith("cpu"))
            return;
        const parts = line.split(/\s+/).slice(1).map(Number);
        const total = parts.reduce((a, b) => a + (isFinite(b) ? b : 0), 0);
        const idle = (parts[3] || 0) + (parts[4] || 0);
        if (root.lastTotal > 0 && total > root.lastTotal) {
            const dt = total - root.lastTotal;
            const di = idle - root.lastIdle;
            root.load = Math.max(0, Math.min(100, 100 * (1 - di / dt)));
        }
        root.lastTotal = total;
        root.lastIdle = idle;
    }

    // Primary source: kestrel-sysstat (one sampler for the whole shell).
    // The `cat` fork below is only the fallback when it is not running.
    Socket {
        id: sysstat
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/kestrel-sysstat.sock"
        connected: true
        parser: SplitParser {
            onRead: message => {
                try {
                    const s = JSON.parse(message);
                    if (s.cpu !== undefined)
                        root.load = Number(s.cpu);
                } catch (e) { /* keep last good sample */ }
            }
        }
    }

    Process {
        id: stat
        command: ["cat", "/proc/stat"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.sample(text)
        }
    }

    Timer {
        interval: 2000
        running: !sysstat.connected
        repeat: true
        triggeredOnStart: true
        onTriggered: stat.running = true
    }

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        label: root.text
        iconSize: 0
        interactive: true
        // The reference CPU chip opens the process monitor.
        onClicked: Quickshell.execDetached(["setsid", "uwsm-app", "--", "xdg-terminal-exec", "btop"])
    }
}
