import QtQuick 2.9
import "../ui"
// A show's title: its TMDB logo (fitted, bottom-left), or its name in large type when it has none (or it failed).
// Home fetches the shelf's logos ahead at the same decode width, so they come from the image cache.
Item {
    id: mark
    property var scene: null
    property real maxW: 620
    property real maxH: 220
    property bool twoLines: false
    readonly property string logo: scene && scene.logo ? scene.logo : ''
    readonly property int decodeW: 700
    readonly property real inkHeight: img.status === Image.Ready ? img.height : fallback.paintedHeight

    // Read the final mip level once per fragment from a tiny copy of the title.
    // Unpremultiplying its average colour keeps thin white lettering and solid white logos equally legible.
    ShaderEffectSource {
        id: logoColor
        sourceItem: img.status === Image.Ready ? img : null
        textureSize: Qt.size(32, 16); mipmap: true; smooth: true; visible: false
    }
    ShaderEffect {
        anchors.centerIn: img
        anchors.verticalCenterOffset: -18
        width: 5.8 * (130 + 0.59 * img.width); height: 5.8 * (153 + 0.12 * img.height)
        visible: img.status === Image.Ready
        property variant meanColor: logoColor
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D meanColor;
            uniform lowp float qt_Opacity;
            void main() {
                lowp vec4 avg = texture2D(meanColor, vec2(0.5), 8.0);
                highp float white = min(avg.r, min(avg.g, avg.b)) / max(0.001, avg.a);
                highp vec2 p = (qt_TexCoord0 - 0.5) * 5.8;
                highp float cloud = max(0.0, (exp(-0.5 * dot(p,p)) - 0.015) / 0.985);
                gl_FragColor = vec4(0.0, 0.0, 0.0, qt_Opacity * 0.52 * smoothstep(0.78,0.96,white) * cloud);
            }"
    }
    Image {
        id: img
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        // Decoded at decodeW (TMDB originals can be 3000+ px); fitted into maxW x maxH, kept at its aspect.
        sourceSize.width: mark.decodeW
        readonly property real k: implicitWidth > 0 ? Math.min(mark.maxW / implicitWidth, mark.maxH / implicitHeight, 1) : 0
        width: implicitWidth * k
        height: implicitHeight * k
        source: mark.logo
        asynchronous: true
        smooth: true
        mipmap: true
        fillMode: Image.PreserveAspectFit
    }
    UiText {
        id: fallback
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: mark.maxW
        visible: !!(mark.scene && mark.scene.item) && (!mark.logo || img.status !== Image.Ready)
        text: mark.scene && mark.scene.item ? mark.scene.item.name : ''
        wrapMode: Text.WordWrap
        maximumLineCount: mark.twoLines ? 2 : 1
        elide: Text.ElideRight
        font.weight: Font.Bold; font.pixelSize: 76
        lineHeight: 88; lineHeightMode: Text.FixedHeight
        color: 'white'
    }
}
