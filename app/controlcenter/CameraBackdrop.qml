import QtQuick 2.9
import "../design/materials"
import "../design/materials/MaterialStyles.js" as Styles

Item {
    id: capture
    property Item picture
    property real spread: Styles.control.blurSpread
    property bool pictureReady
    property rect sampleRect
    readonly property alias sharp: rawPicture
    readonly property alias soft: softPicture
    ShaderEffectSource {
        id: rawPicture
        visible: false; live: true; smooth: true
        sourceItem: capture.visible && capture.pictureReady ? capture.picture : null
        sourceRect: capture.sampleRect
        textureSize: Qt.size(Math.max(1, Math.ceil(sourceRect.width)), Math.max(1, Math.ceil(sourceRect.height)))
    }
    BlurPass {
        id: halfPicture
        inputTexture: rawPicture
        textureSize: Qt.size(Math.max(1, Math.ceil(rawPicture.textureSize.width / 2)),
                             Math.max(1, Math.ceil(rawPicture.textureSize.height / 2)))
        spread: capture.spread
    }
    BlurPass {
        id: softPicture
        inputTexture: halfPicture
        textureSize: rawPicture.textureSize
        up: true
        spread: capture.spread
    }

}
