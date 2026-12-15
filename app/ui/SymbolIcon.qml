import QtQuick 2.9
import "Symbols.js" as Symbols

// Source RGB is premultiplied. Only template symbols are recolored.
// Fit the quad directly instead of rendering a separate mask layer per icon.
Item {
    id: icon
    property string symbol
    property string glyph
    property string imageMask
    property string mode: "auto"
    // Per-surface optical masters are exported by tools/artwork/symbols.py.
    property string profile
    property string weight: "regular"
    property real mipBias: 0
    property color ink: "white"
    property bool lightBackground: ink.r * .213 + ink.g * .715 + ink.b * .072 < .5
    readonly property var spec: imageMask ? null : Symbols.resolve(symbol, glyph, mode, lightBackground, weight, profile)
    readonly property bool ready: art.status === Image.Ready
    readonly property bool original: !!spec && spec.original
    implicitWidth: spec && spec.width || art.implicitWidth / 4
    implicitHeight: spec && spec.height || art.implicitHeight / 4
    Image {
        id: art
        visible: false
        smooth: true
        mipmap: true
        source: icon.imageMask || (icon.spec ? Qt.resolvedUrl("../../assets/ui/" + icon.spec.path) : "")
    }
    ShaderEffect {
        anchors.centerIn: parent
        anchors.alignWhenCentered: false
        visible: art.status === Image.Ready
        readonly property real fit: Math.min(icon.width / Math.max(1,art.implicitWidth),
                                             icon.height / Math.max(1,art.implicitHeight))
        width: art.implicitWidth * fit
        height: art.implicitHeight * fit
        property variant source: art
        property color tint: icon.ink
        property real bias: icon.mipBias
        property bool preserve: icon.original
        fragmentShader: "varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform lowp vec4 tint;
            uniform bool preserve;
            uniform mediump float bias;
            uniform lowp float qt_Opacity;
            void main() {
                lowp vec4 pixel = texture2D(source, qt_TexCoord0, bias);
                gl_FragColor = (preserve ? pixel : tint * pixel.a) * qt_Opacity;
            }"
    }
}
