import QtQuick 2.9

ShaderEffect {
    id: illustration
    property string art
    property var theme
    readonly property bool symbol: art === 'landscape' || art === 'photos'
    width: symbol ? 540 : 800
    height: symbol ? 540 : 450
    property bool templateImage: art === 'landscape'
    property color ink: theme.illustrationColor
    property real corner: symbol ? 0 : 30
    property size sizePx: Qt.size(width, height)
    property variant image: artwork
    Image {
        id: artwork
        visible: false
        source: !illustration.art ? '' : '../../assets/ui/screen-saver/' + (illustration.art === 'photos' ?
                (illustration.theme.light ? 'photos-light.png' : 'photos-dark.png') :
                illustration.art + (illustration.templateImage || illustration.art === 'snoopy' ? '.png' : '.jpg'))
        smooth: true
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D image;
        uniform lowp float qt_Opacity;
        uniform lowp vec4 ink;
        uniform bool templateImage;
        uniform highp float corner;
        uniform highp vec2 sizePx;
        void main() {
            highp vec2 q = (abs(qt_TexCoord0 - 0.5) - 0.5) * sizePx + corner;
            highp float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
            lowp vec4 col = texture2D(image, qt_TexCoord0);
            gl_FragColor = (templateImage ? ink * col.a : col) * (clamp(0.5 - dist, 0.0, 1.0) * qt_Opacity);
        }"
}
