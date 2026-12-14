import QtQuick 2.9
import "../design/materials/TileLighting.js" as Lighting

// Apply the shared tile lighting to image artwork in one pass.
ShaderEffect {
    id: root
    property alias source: img.source
    property alias loadAsync: img.asynchronous
    property alias status: img.status
    property real radius: 28
    property real lit: 0
    property bool poster: false
    property string tileGradient: ""
    property variant alternateTexture: null
    property variant tex: alternateTexture || img
    property size px: Qt.size(width, height)

    Image {
        id: img
        visible: false
        asynchronous: true
        smooth: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Math.round(root.width * 2), Math.round(root.height * 2))
    }

    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform sampler2D tex;
        uniform highp vec2 px;
        uniform highp float radius;
        uniform lowp float lit;
        uniform bool poster;

        " + Lighting.shader + "
        void main() {
            highp vec2 lighting = tileLighting(qt_TexCoord0 * px, px, radius, lit, poster);
            lowp vec4 col = texture2D(tex, qt_TexCoord0);
            " + Lighting.gradientShader(tileGradient) + "
            col.rgb += (col.a - col.rgb) * lighting.y;
            gl_FragColor = col * lighting.x * qt_Opacity;
        }
    "
}
