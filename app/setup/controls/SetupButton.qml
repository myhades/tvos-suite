import QtQuick 2.9
import "../../ui"
import "../../design/focus"
import "../../design/materials"
import "../../design/materials/MaterialStyles.js" as Styles

Item {
    id: button
    property string label
    property Item surface
    property bool highlighted
    property bool pressed
    property bool turning
    property bool waiting
    property bool busy
    property real spinnerMix: busy ? 1 : 0
    Behavior on spinnerMix {
        SequentialAnimation {
            PauseAnimation { duration:button.busy ? 155 : 0 }
            NumberAnimation { duration:115; easing.type:Easing.InOutSine }
        }
    }
    property bool suspended
    SettingsRowMotion { id:focusGate; highlighted:!button.suspended }
    readonly property real lit: (highlighted ? 1 : 0)*focusGate.fill
    readonly property real expansion: selection*focusGate.outset/4
    property real selection: highlighted ? 1 : 0
    Behavior on selection { NumberAnimation { duration:button.turning ? (button.highlighted ? 0 : 17) : 130; easing.type:Easing.InOutSine } }
    width:500; height:86
    Item {
        anchors.centerIn:parent
        scale:button.pressed ? .96 : 1
        Behavior on scale { NumberAnimation { duration:button.pressed ? 85 : 130; easing.type:Easing.OutQuad } }
        width:button.width+10*button.expansion; height:70+8*button.expansion
        Shadow {
            visible:button.selection>0; opacity:button.selection*focusGate.fill
            shapeW:parent.width; shapeH:parent.height
            radius:shapeH/2; blur:52; dy:8; strength:.62
        }
        GlassButtonFill {
            anchors.fill:parent
            surface:button.surface
            tone:Styles.setup.buttonTone
            focusTone:Styles.setup.focusTone
            emphasis:button.lit
        }
        UiText {
            anchors.centerIn:parent; width:button.width-44
            horizontalAlignment:Text.AlignHCenter; elide:Text.ElideRight
            font:Style.tvBody
            fontSizeMode:Text.HorizontalFit; minimumPixelSize:24
            readonly property color focusedInk: Styles.button.focusInk
            color:Qt.tint(Styles.button.ink,Qt.rgba(focusedInk.r,focusedInk.g,focusedInk.b,button.lit))
            property real emphasis:button.waiting && !button.busy ? .48 : 1
            Behavior on emphasis { NumberAnimation { duration:100 } }
            opacity:emphasis*(1-button.spinnerMix)
            text:button.label
        }
        Loader {
            anchors.centerIn:parent
            active:button.spinnerMix>0
            opacity:button.spinnerMix
            sourceComponent:ActivitySpinner { width:38; height:38 }
        }
    }
}
