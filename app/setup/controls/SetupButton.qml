import QtQuick 2.9
import "../../ui"
import "../../design/focus"
import "../../design/materials"
import "../../design/materials/MaterialStyles.js" as Styles

Item {
    id: button
    property bool compact:false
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
            // Detailed Setup, 6:01.85. About five frames from focus loss to first spinner ink.
            PauseAnimation { duration:button.busy ? 160 : 0 }
            NumberAnimation { duration:90; easing.type:Easing.InOutSine }
        }
    }
    property bool suspended
    SettingsRowMotion { id:focusGate; highlighted:!button.suspended }
    readonly property real lit: inkFocus*focusGate.fill
    property real inkFocus:highlighted ? 1 : 0
    Behavior on inkFocus { NumberAnimation { duration:button.turning ? 0 : 55 } }
    readonly property real expansion: selection*focusGate.outset/4
    property real selection: highlighted ? 1 : 0
    Behavior on selection { NumberAnimation { duration:button.turning ? (button.highlighted ? 0 : 17) : 130; easing.type:Easing.InOutSine } }
    width:500; height:compact ? 68 : 86
    Item {
        anchors.centerIn:parent
        scale:button.pressed && !button.compact ? .98 : 1
        Behavior on scale { NumberAnimation { duration:button.pressed ? 85 : 130; easing.type:Easing.OutQuad } }
        property real squeeze:button.compact && button.pressed ? 6 : 0
        Behavior on squeeze { NumberAnimation { duration:85; easing.type:Easing.OutQuad } }
        width:button.compact ? Math.min(570,caption.implicitWidth+60)+6*button.expansion-squeeze : button.width+10*button.expansion
        height:button.compact ? 52+6*button.expansion-squeeze : 70+8*button.expansion
        Shadow {
            visible:button.selection>0; opacity:button.selection*focusGate.fill
            shapeW:parent.width; shapeH:parent.height
            radius:shapeH/2; blur:52; dy:8; strength:.62
        }
        GlassButtonFill {
            anchors.fill:parent
            opacity:button.compact ? button.lit : 1
            surface:button.surface
            tone:Styles.setup.buttonTone
            focusTone:Styles.setup.focusTone
            emphasis:button.lit
        }
        UiText {
            id:caption
            anchors.centerIn:parent; width:button.compact ? parent.width-34 : button.width-44
            horizontalAlignment:Text.AlignHCenter; elide:Text.ElideRight
            font:button.compact ? Style.face(25,Font.Medium) : Style.tvBody
            fontSizeMode:Text.HorizontalFit; minimumPixelSize:button.compact ? 19 : 24
            readonly property color focusedInk: Styles.button.focusInk
            color:Qt.tint(Styles.button.ink,Qt.rgba(focusedInk.r,focusedInk.g,focusedInk.b,button.lit))
            property real emphasis:button.waiting && !button.busy ? .48 : 1
            Behavior on emphasis { NumberAnimation { duration:65 } }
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
