import QtQuick 2.9
import "../design/materials/TileLighting.js" as Lighting

// Paint text-only app tiles directly. Other cards use a transparent light overlay.
ShaderEffect {
    property real radius: 28
    property real lit: 0
    property color fill: "transparent"
    property size px: Qt.size(width, height)
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform highp vec2 px;
        uniform highp float radius;
        uniform lowp float lit;
        " + (fill.a > 0 ? Lighting.appShader + "
        uniform lowp vec4 fill;
        void main() {
            gl_FragColor = lightIcon(fill, qt_TexCoord0, px, radius, lit) * qt_Opacity;
        }" : Lighting.shader + "
        void main() {
            highp vec2 lighting = tileLighting(qt_TexCoord0 * px, px, radius, lit, false);
            gl_FragColor = vec4(lighting.y * lighting.x * qt_Opacity);
        }
    ")
}
