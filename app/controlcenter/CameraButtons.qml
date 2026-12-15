import QtQuick 2.9
import "../ui"

Row {
    id: buttons
    property Item picture
    property bool pictureReady: false
    property real motion
    property var actions: []
    property int selectedIndex: -1
    property real diameter: 80
    property bool pointerEnabled: true
    property bool interactive: true
    signal hovered(int index)
    signal activated(int index)

    readonly property rect sampleRect: {
        motion; x; y; scale;
        if (!picture || !visible) return Qt.rect(0, 0, 1, 1);
        var top = mapToItem(picture, -30, -30);
        var bottom = mapToItem(picture, width + 30, height + 30);
        return Qt.rect(top.x, top.y, bottom.x - top.x, bottom.y - top.y);
    }

    CameraBackdrop {
        id: backdrop
        picture: buttons.picture
        pictureReady: buttons.pictureReady
        sampleRect: buttons.sampleRect
    }

    Repeater {
        model: buttons.actions.length
        delegate: Item {
            id: button
            readonly property var action: buttons.actions[index] || ({})
            readonly property bool selected: buttons.selectedIndex === index
            property real focusAmount: selected ? 1 : 0
            Behavior on focusAmount { NumberAnimation { duration:135; easing.type:Easing.OutCubic } }
            width: buttons.diameter; height: width
            scale: 1 + .12 * focusAmount
            Accessible.role: Accessible.Button
            Accessible.name: Ui.text(action.name || "")
            CenterSurface {
                anchors.fill: parent
                start: { buttons.sampleRect; button.scale; return mapToItem(buttons.picture, 0, 0); }
                end: { buttons.sampleRect; button.scale; return mapToItem(buttons.picture, width, height); }
                sharp: backdrop.sharp
                soft: backdrop.soft
                sampleRect: buttons.sampleRect
                sampleMix: buttons.pictureReady ? 1 : 0
                blurProgress: 1
                // This texture is the camera itself. The overlay transmission
                // correction would blend the footer gradient into the rim twice.
                sampled: false
                rimVisibility: 0.65 * (1 - button.focusAmount)
                focusAmount: button.focusAmount
            }
            SymbolIcon {
                anchors.centerIn: parent
                visible: button.action.corner === undefined
                profile: "camera"
                readonly property bool pipAction: glyph === "camera-pip" || symbol === "pip.exit"
                width: button.width * (pipAction ? .60 : glyph === "camera-grid" ? .525 : .40)
                height: button.width * (pipAction ? .49 : glyph === "camera-grid" ? .43 : .40)
                glyph: button.action.glyph || ""
                symbol: button.action.symbol || ""
                ink: button.selected ? "#101010" : "white"
            }
            Rectangle {
                anchors.centerIn: parent
                visible: button.action.corner !== undefined
                width: button.width * .49; height: width * .72; radius: 4
                color: "transparent"; border.width: 2
                border.color: button.selected ? "#101010" : "white"
                Rectangle {
                    width: parent.width * .36; height: parent.height * .38; radius: 1.5
                    x: button.action.corner >= 2 ? 4 : parent.width-width-4
                    y: button.action.corner === 1 || button.action.corner === 2 ? 4 : parent.height-height-4
                    color: parent.border.color
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: buttons.interactive
                hoverEnabled: buttons.pointerEnabled
                onPositionChanged: buttons.hovered(index)
                onClicked: buttons.activated(index)
            }
        }
    }
}
