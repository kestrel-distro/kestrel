import QtQuick
import Qt5Compat.GraphicalEffects
import "../../../../../barkit" as Pill
import "../../../../../services"
import "../kit" as K

Item {
    id: root

    required property var scene
    required property string lane
    property bool present: true

    readonly property real markSize: Math.max(16, (K.Style.barH - 8) * K.Style.scale)
    readonly property real sealSize: 34 * K.Style.scale
    readonly property real opticalOffset: markMetrics.imageMode ? 0
        : markMetrics.boundingRect.y + markMetrics.boundingRect.height / 2
            - markMetrics.tightBoundingRect.y - markMetrics.tightBoundingRect.height / 2

    implicitWidth: sealSize + 2 * K.Style.hitPad
    implicitHeight: K.Style.barH
    height: K.Style.barH

    TextMetrics {
        id: markMetrics
        readonly property bool imageMode: Theme.markSource.length > 0
        text: Theme.mark
        font.family: Theme.fontJp
        font.pixelSize: root.markSize
        font.weight: Font.Black
    }

    Item {
        id: seal
        anchors.centerIn: parent
        width: root.sealSize
        height: width
        scale: press.pressScale

        K.Press {
            id: press
            radius: K.Style.radius
            onClicked: root.scene.openSettings("")
            onRightClicked: root.scene.toggleLauncher()
        }

        // Kestrel port: the seal is the Kestrel bird, shipped with the shell and
        // tinted to the live accent. Plain Image + ColorOverlay because the
        // shared brand widget resolves no source here.
        Image {
            id: bird
            anchors.centerIn: parent
            width: root.markSize
            height: root.markSize
            source: Qt.resolvedUrl("../../../../../assets/kestrel-logo-solid.png")
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: status === Image.Ready
        }
        ColorOverlay {
            anchors.fill: bird
            source: bird
            color: K.Style.accent
            visible: bird.visible
        }
        Text {
            anchors.centerIn: parent
            visible: !bird.visible
            text: "K"
            color: K.Style.accent
            font.family: Theme.font
            font.weight: Font.Black
            font.pixelSize: root.markSize
        }
    }


    K.Hint {
        target: root
        text: "Orpheus settings"
        shown: press.hovered
    }
}
