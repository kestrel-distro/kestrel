pragma ComponentBehavior: Bound

import QtQuick
import "../../../../services"

// Current temperature with the condition's glyph. Self-hides until the weather
// service has a reading, so a fresh session does not show an empty chip.
Item {
    id: root

    required property string edge
    required property real scale
    signal menuRequested(string id, rect ownerRect)

    readonly property bool selfShown: Weather.available && Weather.temp.length > 0
    readonly property string code: Weather.current ? String(Weather.current.code || "") : ""
    readonly property string glyph: {
        const c = root.code.toLowerCase();
        if (c.indexOf("rain") >= 0) return "weather-rain";
        if (c.indexOf("snow") >= 0) return "weather-snow";
        if (c.indexOf("thunder") >= 0) return "weather-thunderstorm";
        if (c.indexOf("fog") >= 0 || c.indexOf("mist") >= 0) return "weather-fog";
        if (c.indexOf("cloud") >= 0) return "weather-cloudy";
        return "weather-clear-day";
    }

    visible: selfShown
    implicitWidth: selfShown ? btn.implicitWidth : 0
    implicitHeight: selfShown ? btn.implicitHeight : 0

    RailButton {
        id: btn
        anchors.centerIn: parent
        edge: root.edge
        scale: root.scale
        icon: root.glyph
        label: Weather.temp
        onClicked: root.menuRequested("weather", Qt.rect(0, 0, btn.width, btn.height))
    }
}
