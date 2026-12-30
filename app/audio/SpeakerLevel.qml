import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: slider
    property var device
    property string route
    property bool expanded
    property bool highlighted
    property bool light
    property bool pointerEnabled: false
    signal pointed()
    scale: highlighted ? 1.055 : 1
    Behavior on scale { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
    MouseArea {
        anchors.fill: parent
        enabled: slider.expanded && slider.pointerEnabled
        hoverEnabled: enabled
        onPositionChanged: slider.pointed()
        onPressed: slider.pointed()
    }
    readonly property real level: (expanded || reveal > 0) && device && route ? device.volumeOf(route) : -1
    readonly property color ink: light ? "#28282b" : "#ffffff"
    height: 58
    property real reveal: expanded ? 1 : 0
    Behavior on reveal { SpeakerReflow {} }
    readonly property real fade: Math.min(1,Math.max(0,(reveal-.38)/.62))
    visible: reveal > .38
    opacity: fade*fade*(3-2*fade)
    transform: Translate { y: -slider.height*.48*(1-slider.reveal) }
    // Most output rows never show a slider. Keep the reveal clock on the
    // row so its artwork survives the entire closing animation.
    Loader {
        anchors.fill: parent
        active: slider.expanded || slider.reveal > 0
        sourceComponent: Item {
            SymbolIcon {
                x: 25; width: 43; height: 34; anchors.verticalCenter: parent.verticalCenter
                symbol: slider.level===0 ? "speaker.slash.fill" : "speaker.wave.3.fill"
                ink: slider.ink; mode:"mono"
            }
            Item {
                x: 90; width: parent.width-x-26; height: slider.highlighted ? 32 : 26
                Behavior on height { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.fill: parent; radius: height/2; color: slider.ink; opacity: slider.light ? .18 : .32 }
                Rectangle {
                    visible: slider.level>0
                    width: Math.min(parent.width, Math.max(height, parent.width*slider.level/100))
                    height: parent.height; radius: height/2
                    color: slider.ink
                    opacity: slider.highlighted ? 1 : .86
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    Behavior on width { NumberAnimation { duration:160; easing.type:Easing.OutCubic } }
                    Item {
                        anchors.right: parent.right
                        width: parent.height; height: width
                        Shadow {
                            shapeW: parent.width; shapeH: parent.height
                            radius: shapeH/2; blur: shapeH*.36
                            x: -extent-shapeW*.045; dy: shapeH*.09
                            strength: .15
                        }
                        Rectangle { anchors.fill: parent; radius: height/2; color: slider.ink }
                    }
                }
                UiText {
                    anchors.centerIn: parent; visible: slider.level<0
                    text: "–"; color: slider.ink; font: Style.face(22, Font.Normal)
                }
            }
        }
    }
}
