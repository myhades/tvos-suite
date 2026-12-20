import QtQuick 2.9
import "../controlcenter"
import "../ui"
import "../design/materials/MaterialStyles.js" as Styles

Row {
    id: buttons
    property Item picture
    property bool pictureReady: false
    property real motion
    property var actions: []
    property int selectedIndex: -1
    property bool compact: false
    property real reveal: 1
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
        spread: buttons.compact ? Styles.pictureControls.blurSpread : Styles.control.blurSpread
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
            scale: buttons.reveal * (1 + (buttons.compact ? .17 : .12) * focusAmount)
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
                pictureControl: buttons.compact
                rimVisibility: (buttons.compact ? 1 : .65) * (1 - button.focusAmount)
                focusAmount: button.focusAmount
            }
            SymbolIcon {
                anchors.centerIn: parent
                visible: button.action.corner === undefined
                profile: "camera"
                readonly property bool pipAction: glyph === "camera-pip" || symbol === "pip.exit"
                width: button.width * (pipAction ? (buttons.compact ? .54 : .60) : glyph === "camera-grid" ? .525 : buttons.compact ? .34 : .40)
                height: button.width * (pipAction ? (buttons.compact ? .44 : .49) : glyph === "camera-grid" ? .43 : buttons.compact ? .34 : .40)
                glyph: button.action.glyph || ""
                symbol: button.action.symbol || ""
                ink: button.selected ? "#101010" : "white"
            }
            Rectangle {
                anchors.centerIn: parent
                visible: button.action.corner !== undefined
                width: button.width * .49; height: width * .72; radius: 4
                antialiasing: true
                color: "transparent"; border.width: buttons.compact ? 3 : 2
                border.color: button.selected ? "#101010" : "white"
                Rectangle {
                    width: parent.width * .36; height: parent.height * .38; radius: 1.5
                    readonly property real inset: buttons.compact ? 6 : 4
                    x: button.action.corner >= 2 ? inset : parent.width-width-inset
                    y: button.action.corner === 1 || button.action.corner === 2 ? inset : parent.height-height-inset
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
