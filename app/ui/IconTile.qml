import QtQuick 2.9
import "../design/materials/TileLighting.js" as Lighting

// Without 5:3 artwork, centre the native icon at one tile height (Medium).
// Its edge colour fills the sides, with the app colour as fallback for transparent edges.
ShaderEffect {
    id: root
    property alias source: img.source
    property alias loadAsync: img.asynchronous
    property alias status: img.status
    property color color: '#3a3c46'
    // Settings composites the plain artwork before rounding the preview.
    property bool decorate: true
    property real radius: 28
    property real lit: 0
    property variant tex: img
    property size px: Qt.size(width, height)
    property real iconHeight: height
    property real iconCenterY: height / 2
    readonly property real aspect: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 1
    readonly property real fitHeight: Math.min(iconHeight, width / Math.max(0.01, aspect))
    readonly property size iconPx: Qt.size(fitHeight * aspect, fitHeight)

    Image {
        id: img
        visible: false
        asynchronous: true
        smooth: true
        mipmap: true
        sourceSize: Qt.size(512, 512)
    }

    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform sampler2D tex;
        uniform lowp vec4 color;
        uniform highp vec2 px;
        uniform highp vec2 iconPx;
        uniform highp float iconCenterY;
        uniform highp float radius;
        uniform lowp float lit;
        uniform bool decorate;

        " + Lighting.shader + "
        void main() {
            highp vec2 p = qt_TexCoord0 * px;
            highp vec2 c = vec2(px.x * 0.5, iconCenterY);
            // Ground: the icon's own edge colour (average of its four edge midpoints), else the brand colour.
            lowp vec4 e = (texture2D(tex, vec2(0.02, 0.5)) + texture2D(tex, vec2(0.98, 0.5)) +
                           texture2D(tex, vec2(0.5, 0.02)) + texture2D(tex, vec2(0.5, 0.98))) * 0.25;
            lowp vec3 ground = e.a > 0.9 ? e.rgb / e.a : color.rgb;
            highp vec2 uv = (p - (c - iconPx * 0.5)) / iconPx;
            lowp vec4 icon = (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) ? texture2D(tex, uv) : vec4(0.0);
            lowp vec3 col = icon.rgb + ground * (1.0 - icon.a);

            highp vec2 lighting = decorate ? tileLighting(p, px, radius, lit, false) : vec2(1.0, 0.0);
            col += (1.0 - col) * lighting.y;
            gl_FragColor = vec4(col, 1.0) * lighting.x * qt_Opacity;
        }
    "
}
