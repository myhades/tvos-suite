import QtQuick 2.9
import "MenuBlur.js" as MenuBlur

// A live, cropped glass texture. Filter before halving the horizontal resolution;
// the material shader applies the second pass at the original vertical resolution.
ShaderEffectSource {
    id: glass
    property Item sceneSource
    property string kernel: MenuBlur.shader
    property bool fullWidth: false
    property real blurScale: 1
    property real blurInset: 0
    readonly property alias sharp: raw
    property rect captureRect
    sourceItem: sceneSource ? horizontal : null
    textureSize: Qt.size(Math.max(1, Math.ceil(captureRect.width / (fullWidth ? 1 : 2))), Math.max(1, Math.ceil(captureRect.height)))
    smooth: true; live: true; visible: false

    ShaderEffectSource {
        id: raw
        sourceItem: glass.sceneSource
        sourceRect: glass.captureRect
        textureSize: Qt.size(Math.max(1, Math.ceil(sourceRect.width)), Math.max(1, Math.ceil(sourceRect.height)))
        smooth: true; live: true; visible: false
    }
    ShaderEffect {
        id: horizontal
        width: glass.captureRect.width; height: glass.captureRect.height
        visible: false
        property variant source: raw
        property size blurExtent: Qt.size(width, height)
        property real blurInset: glass.blurInset
        property real texel: glass.blurScale / raw.textureSize.width
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform highp float texel;
            uniform lowp float qt_Opacity;
            " + glass.kernel + "
            void main() { gl_FragColor = vec4(blurMenu(qt_TexCoord0, vec2(texel, 0.0)), 1.0) * qt_Opacity; }"
    }
}
