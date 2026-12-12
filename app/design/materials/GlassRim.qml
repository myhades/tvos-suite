import QtQuick 2.9
import "MaterialStyles.js" as Styles
import "GlassLighting.js" as Lighting

// Paint just the bevel over the existing fill, using the shared backdrop texture.
ShaderEffect {
    property variant backdrop
    property size sceneSize
    property point origin
    property real surfaceScale: 1
    property real corner
    property color fill
    readonly property real rimBand: Styles.folderRim.band
    readonly property real rimTrim: Styles.folderRim.trim
    readonly property real rimGain: Styles.folderRim.rimGain
    readonly property real bend: Styles.folderRim.bend
    property size px: Qt.size(width, height)
    visible: !!backdrop && opacity > 0
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D backdrop;
        uniform highp vec2 sceneSize;
        uniform highp vec2 origin;
        uniform highp vec2 px;
        uniform highp float surfaceScale;
        uniform highp float corner;
        uniform lowp vec4 fill;
        uniform highp float rimBand;
        uniform highp float rimTrim;
        uniform highp float rimGain;
        uniform highp float bend;
        uniform lowp float qt_Opacity;
        " + Lighting.shader + "
        void main() {
            highp vec2 p = qt_TexCoord0 * px;
            highp vec2 v = p - 0.5 * px;
            highp vec2 q = abs(v) - (0.5 * px - corner);
            highp float d = roundDistance(q, corner);
            highp float depth = max(0.0, -d);
            if (d > 0.5 || depth >= glassLipDepth) { gl_FragColor = vec4(0.0); return; }
            highp vec2 n = glassNormal(q, sign(v));
            highp vec2 pos = origin + surfaceScale * p;
            lowp vec3 ground = texture2D(backdrop, pos/sceneSize).rgb;
            lowp vec3 ray = texture2D(backdrop, (pos - n*glassBend(depth, rimBand, bend)*surfaceScale)/sceneSize).rgb;
            lowp vec3 reflected = glassRim(ground, ray, n, depth, rimTrim, rimGain);
            lowp vec3 edge = mix(reflected, fill.rgb / max(fill.a, 0.001), fill.a);
            lowp float a = clamp(0.5-d,0.0,1.0) * (1.0-smoothstep(glassLipDepth-1.0,glassLipDepth,depth)) * qt_Opacity;
            gl_FragColor = vec4(edge*a,a);
        }"
}
