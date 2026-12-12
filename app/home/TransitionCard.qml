import QtQuick 2.9
import "HomeMotion.js" as Motion

ShaderEffect {
    property rect origin
    property size viewport
    property real travel: 1
    property real pageScale: 1
    property real iconInk: 0
    property real iconShrink: .16
    property variant icon
    property variant surface

    x: origin.x * (1-travel)
    y: origin.y * (1-travel)
    width: origin.width + (viewport.width-origin.width)*travel
    height: origin.height + (viewport.height-origin.height)*travel
    property size sizePx: Qt.size(width, height)
    property real corner: (1-travel) * (origin.height * 28/150 + 100*travel)
    property real iconSize: 1 - iconShrink * Motion.blend(.05, .59, travel)
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D icon;
        uniform sampler2D surface;
        uniform highp vec2 sizePx;
        uniform highp float corner;
        uniform highp float iconInk;
        uniform highp float iconSize;
        uniform highp float pageScale;
        uniform lowp float qt_Opacity;
        highp float rounded(highp vec2 point, highp vec2 size, highp float r) {
            highp vec2 q = abs(point) - size*.5 + r;
            highp float d = length(max(q,0.0)) + min(max(q.x,q.y),0.0) - r;
            return 1.0-smoothstep(-0.8,0.25,d);
        }
        void main() {
            highp vec2 point = (qt_TexCoord0-.5)*sizePx;
            highp float edge = corner <= 0.0 ? 1.0 : rounded(point, sizePx, corner);
            highp float tileEdge = rounded(point, sizePx*iconSize, sizePx.x*iconSize*.112);
            // Keep the icon and app content undistorted as the card changes aspect.
            highp float aspect = sizePx.x / sizePx.y;
            highp vec2 tileUV = (qt_TexCoord0-.5)*vec2(min(1.0,aspect/(5.0/3.0)),min(1.0,(5.0/3.0)/aspect))/iconSize+.5;
            highp vec2 appUV = (qt_TexCoord0-.5)*vec2(min(1.0,aspect/(16.0/9.0)),min(1.0,(16.0/9.0)/aspect))+.5;
            // The page backs the icon throughout the dissolve. Its interior stays opaque.
            highp vec4 page = texture2D(surface, clamp((appUV-.5)/pageScale+.5, 0.0, 1.0));
            highp vec4 tile = vec4(0.0);
            if (iconInk > 0.0) tile = texture2D(icon, tileUV) * (tileEdge * iconInk);
            gl_FragColor = (tile + (1.0-tile.a)*page) * (edge*qt_Opacity);
        }"
}
