import QtQuick 2.9
import "../design/materials/TileLighting.js" as Lighting
import "../design/focus/FocusMotion.js" as FocusMotion

// Apply the shared tile lighting to image artwork in one pass.
ShaderEffect {
    id: root
    property alias source: img.source
    property alias loadAsync: img.asynchronous
    property alias status: img.status
    property real radius: 28
    property real lit: 0
    property bool poster: false
    property bool appIcon: false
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
        // Keep the focused gear aligned to texels at 2x, including its 2% zoom.
        readonly property real artworkScale: root.tileGradient === "settings" ? FocusMotion.tileFocusScale * 1.02 : 1
        sourceSize: Qt.size(2 * Math.round(root.width * artworkScale), 2 * Math.round(root.height * artworkScale))
    }

    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform sampler2D tex;
        uniform highp vec2 px;
        uniform highp float radius;
        uniform lowp float lit;
        uniform bool poster;

        " + (appIcon ? Lighting.appShader : Lighting.shader) + "
        void main() {
            " + Lighting.sampleArtwork(tileGradient) + "
            " + (appIcon ? "gl_FragColor = lightIcon(col, qt_TexCoord0, px, radius, lit) * qt_Opacity;" : "
            highp vec2 lighting = tileLighting(qt_TexCoord0 * px, px, radius, lit, poster);
            col.rgb += (col.a - col.rgb) * lighting.y;
            gl_FragColor = col * lighting.x * qt_Opacity;") + "
        }
    "
}
