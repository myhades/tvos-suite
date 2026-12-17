import QtQuick 2.9
import "HomeMotion.js" as Motion

ShaderEffect {
    property rect origin
    property size viewport
    property real travel: 1
    property real pageScale: 1
    property real iconInk: 0
    property real iconShrink: .16
    property bool openingIcon: false
    property bool emptyPage: false
    // A cold launch has no app pixels. Let the title dissolve into its own
    // background first, then hand the full window to the launch surface.
    property real artworkInk: openingIcon ? 1 - Motion.blend(.06, .60, travel) : iconInk
    property real backgroundInk: openingIcon ? (emptyPage ? 1 - Motion.blend(.38, .96, travel) : artworkInk) : 0
    property variant icon
    property variant surface

    // The window always follows the icon path. Only the poster scales uniformly.
    property bool poster: false
    readonly property real fit: poster ? Math.min(viewport.width / Math.max(1, origin.width),
                                                 viewport.height / Math.max(1, origin.height)) : 1
    readonly property real posterScale: 1 + (fit - 1) * travel
    x: origin.x * (1 - travel)
    y: origin.y * (1 - travel)
    width: origin.width + (viewport.width - origin.width) * travel
    height: origin.height + (viewport.height - origin.height) * travel
    property size sizePx: Qt.size(width, height)
    property size posterPx: Qt.size(origin.width * posterScale, origin.height * posterScale)
    // Keep the original ratio of the margins, so the poster never slides to centre.
    property point posterOffset: Qt.point(
        (width - posterPx.width) * (origin.x / Math.max(1, viewport.width - origin.width) - .5),
        (height - posterPx.height) * (origin.y / Math.max(1, viewport.height - origin.height) - .5))
    property real posterRadius: originRadius * posterScale
    property real originRadius: origin.height * 28/150
    property real originAspect: origin.width / Math.max(1, origin.height)
    property real corner: (1-travel) * (originRadius + 100*travel)
    property real iconSize: 1 - iconShrink * Motion.blend(.05, .59, travel)
    // The captured artwork already has antialiased corners. Hand coverage back
    // to it as the card seats, including the transparent pixels at its edges.
    property real faceCoverage: poster ? 0 : 1 - Motion.blend(.05, .14, travel)
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D icon;
        uniform sampler2D surface;
        uniform highp vec2 sizePx;
        uniform bool poster;
        uniform highp vec2 posterPx;
        uniform highp vec2 posterOffset;
        uniform highp float posterRadius;
        uniform highp float corner;
        uniform highp float originAspect;
        uniform highp float artworkInk;
        uniform highp float backgroundInk;
        uniform highp float iconSize;
        uniform highp float faceCoverage;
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
            // Keep the icon and app content undistorted as the card changes aspect.
            highp float aspect = sizePx.x / sizePx.y;
            highp vec2 appUV = (qt_TexCoord0-.5)*vec2(min(1.0,aspect/(16.0/9.0)),min(1.0,(16.0/9.0)/aspect))+.5;
            // Keep the destination separate from the shrinking artwork.
            highp vec4 page = texture2D(surface, clamp((appUV-.5)/pageScale+.5, 0.0, 1.0));
            highp vec4 tile = vec4(0.0);
            highp vec4 face = vec4(0.0);
            highp vec4 fill = vec4(0.0);
            if (backgroundInk > 0.0) {
                // Inset past the rounded corners, outside the central mark.
                highp vec4 left = mix(texture2D(icon, vec2(.05,.18)), texture2D(icon, vec2(.05,.82)), qt_TexCoord0.y);
                highp vec4 right = mix(texture2D(icon, vec2(.95,.18)), texture2D(icon, vec2(.95,.82)), qt_TexCoord0.y);
                fill = mix(left, right, qt_TexCoord0.x);
            }
            if (artworkInk > 0.0) {
                highp vec2 tileUV = poster ? (point - posterOffset) / posterPx + .5 :
                    point / (sizePx * iconSize) * vec2(min(1.0,aspect/originAspect),min(1.0,originAspect/aspect)) + .5;
                highp float tileEdge = poster ? rounded(point - posterOffset, posterPx, posterRadius) :
                    rounded(point, sizePx*iconSize, corner*iconSize);
                face = texture2D(icon, tileUV);
                tile = face * (tileEdge * artworkInk);
            }
            // Only the window mask cuts the fill. Never expose a dark rim
            // between the inner artwork and the expanding window.
            highp vec4 art = tile + fill * max(0.0, backgroundInk - tile.a);
            highp vec4 card = (art + (1.0-art.a)*page) * edge;
            gl_FragColor = mix(card, face, faceCoverage) * qt_Opacity;
        }"
}
