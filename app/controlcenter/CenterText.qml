import QtQuick 2.9
import "../ui"

UiText {
    id: label
    property Item center
    property real motion: 0
    property color solidInk: "transparent"
    color: "white"
    layer.enabled: true
    layer.smooth: true
    layer.textureSize: center.layerSize(width,height,1.5)
    layer.effect: CenterInk {
        center: label.center; sampleItem: label; motion: label.motion; solidInk: label.solidInk
    }
}
