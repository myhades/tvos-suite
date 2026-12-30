import QtQuick 2.9
import "MaterialStyles.js" as Styles

// Work in scene pixels so the same material has the same footprint at every output scale.
Item {
    id: blur
    property Item scene
    property alias hideSource: capture.hideSource
    property var material: Styles.folderBackdrop
    property real spread: blur.material.spread
    property real contrast: blur.material.contrast
    property real lift: blur.material.lift
    property real chroma: blur.material.chroma
    readonly property alias texture: output
    readonly property alias halfTexture: capture
    readonly property alias quarterTexture: quarter
    readonly property alias eighthTexture: eighth
    readonly property alias coarseTexture: small
    function level(divisor) {
        return Qt.size(Math.max(1, Math.ceil(width / divisor)), Math.max(1, Math.ceil(height / divisor)));
    }
    ShaderEffectSource {
        id: capture
        sourceItem: blur.scene
        textureSize: blur.level(2)
        smooth: true; visible: false
    }
    BlurPass { id: quarter; inputTexture: capture; textureSize: blur.level(4); spread: blur.spread }
    BlurPass { id: eighth; inputTexture: quarter; textureSize: blur.level(8); spread: blur.spread }
    BlurPass { id: small; inputTexture: eighth; textureSize: blur.level(16); spread: blur.spread }
    BlurPass { id: smallest; inputTexture: small; textureSize: blur.level(32); spread: blur.spread }
    BlurPass { id: wide; up: true; inputTexture: smallest; textureSize: small.textureSize; spread: blur.spread }
    BlurPass { id: medium; up: true; inputTexture: wide; textureSize: eighth.textureSize; spread: blur.spread }
    BlurPass {
        id: output
        anchors.fill: parent; visible: true; up: true
        inputTexture: medium; textureSize: quarter.textureSize; spread: blur.spread
        grade: Qt.vector3d(blur.contrast, blur.chroma, blur.lift)
    }
}
