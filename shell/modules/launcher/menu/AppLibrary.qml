import QtQuick
import Quickshell

// Adapter between the menu's app rows and Quickshell's desktop-entry index.
// The reference menu read this off its shell host; Kestrel has no such host, so
// the same five calls are answered here from DesktopEntries.
QtObject {
    id: root

    signal appsChanged()

    readonly property var entries: DesktopEntries.applications.values

    function sortedEntries(filter) {
        const needle = String(filter || "").toLowerCase();
        const rows = [];
        for (let i = 0; i < entries.length; ++i) {
            const entry = entries[i];
            if (!entry || !entry.name || entry.noDisplay)
                continue;
            if (needle.length > 0
                && String(entry.name).toLowerCase().indexOf(needle) < 0
                && String(entry.id).toLowerCase().indexOf(needle) < 0
                && String(entry.genericName || "").toLowerCase().indexOf(needle) < 0)
                continue;
            rows.push({ entry: entry });
        }
        rows.sort((a, b) => String(a.entry.name).localeCompare(String(b.entry.name)));
        return rows;
    }

    function entryName(entry) {
        return entry ? String(entry.name || "") : "";
    }

    function entrySubtext(entry) {
        if (!entry)
            return "";
        return String(entry.genericName || entry.comment || "");
    }

    function launch(appId, label) {
        for (let i = 0; i < entries.length; ++i) {
            if (entries[i] && String(entries[i].id) === String(appId)) {
                entries[i].execute();
                return;
            }
        }
        if (appId && appId.length > 0)
            Quickshell.execDetached(["gtk-launch", String(appId)]);
    }

    function remove(appId, label) {
        // Uninstalling is a package action, not a desktop-entry one; the menu's
        // delete flow already shells out for it.
    }

    function refreshIcons() {
        root.appsChanged();
    }
}
