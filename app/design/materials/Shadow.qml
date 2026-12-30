import QtQuick 2.9
import "Dither.js" as Dither

/* A soft drop shadow for a rounded rectangle (CSS box-shadow 0 dy blur rgba(0,0,0,strength)), one shader pass.
   The fragment shader reaches zero alpha at distance 0.75 * blur. */
ShaderEffect {
    id: root
    property real radius: 28
    property real rightRadius: radius
    property real blur: 40
    property real dy: 22
    property real strength: 0.5
    // Black alpha is multiplied by the backdrop at blend time. Round at its
    // effective number of SDR levels, keeping tiny shadow tails unbiased.
    property real ditherLevels: 0
    // Keep the original distance field, but don't shade its transparent margins.
    readonly property real extent: blur * 0.75
    property real shapeW: 250
    property real shapeH: 150

    x: -extent
    y: -extent + dy
    width: shapeW + 2 * extent
    height: shapeH + 2 * extent

    property size px: Qt.size(width, height)
    property size shape: Qt.size(shapeW, shapeH)

    fragmentShader: (ditherLevels > 0 ? Dither.threshold : "") + "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform highp vec2 px;
        uniform highp vec2 shape;
        uniform highp float radius;
        uniform highp float rightRadius;
        uniform highp float blur;
        uniform highp float strength;
        uniform highp float ditherLevels;
        void main() {
            highp vec2 p = qt_TexCoord0 * px - px * 0.5;
            highp float r = p.x < 0.0 ? radius : rightRadius;
            highp vec2 q = abs(p) - (shape * 0.5 - vec2(r));
            highp float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
            // CSS blur is a Gaussian with sigma = blur / 2: approximated by a smoothstep over +-blur/2... widened.
            highp float a = 1.0 - smoothstep(-blur * 0.5, blur * 0.75, d);
            highp float alpha = a * a * strength * qt_Opacity;
            " + (ditherLevels > 0 ? "alpha = floor(alpha * ditherLevels + sdrThreshold()) / ditherLevels;" : "") + "
            gl_FragColor = vec4(0.0, 0.0, 0.0, alpha);
        }
    "
}
