import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: button
    property string label
    property bool highlighted
    property bool pressed
    property bool turning
    property real lit: highlighted ? 1 : 0
    Behavior on lit { NumberAnimation { duration:button.turning ? 40 : 100; easing.type:Easing.OutQuad } }
    width:500; height:86
    Item {
        anchors.centerIn:parent
        scale:button.pressed ? .96 : 1
        Behavior on scale { NumberAnimation { duration:110 } }
        width:button.width+10*button.lit; height:70+8*button.lit
        Shadow {
            visible:button.lit>0; opacity:button.lit
            shapeW:parent.width; shapeH:parent.height
            radius:shapeH/2; blur:42; dy:12; strength:.28
        }
        Rectangle {
            anchors.fill:parent; radius:height/2
            color:Qt.rgba(.32+.68*button.lit,.54+.46*button.lit,.72+.28*button.lit,.55+.45*button.lit)
            antialiasing:true
        }
        UiText {
            anchors.centerIn:parent; width:button.width-44
            horizontalAlignment:Text.AlignHCenter; elide:Text.ElideRight
            font.pixelSize:29; font.weight:Font.Medium
            color:Qt.rgba(1-.91*button.lit,1-.9*button.lit,1-.87*button.lit,1)
            text:button.label
        }
    }
}
