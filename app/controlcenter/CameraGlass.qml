import QtQuick 2.9
import "../design/materials"
import "../design/materials/MenuBlur.js" as Blur

ShaderEffect {
    id: glass
    property Item picture
    property bool dark: false
    readonly property real bleed: 24
    property size px: Qt.size(width, height)
    property variant source: sample

    GlassSample {
        id: sample
        sceneSource: glass.visible ? glass.picture : null
        blurScale: 2.2
        captureRect: Qt.rect(glass.x-glass.bleed,glass.y-glass.bleed,
                             glass.width+2*glass.bleed,glass.height+2*glass.bleed)
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform highp vec2 px;
        uniform highp float bleed;
        uniform bool dark;
        uniform lowp float qt_Opacity;
        " + Blur.shader + "
        void main() {
            highp vec2 p = (qt_TexCoord0 - 0.5) * px;
            highp float r = px.y * 0.5;
            highp float distanceToEdge = length(vec2(max(0.0, abs(p.x) - (px.x * 0.5 - r)), p.y)) - r;
            lowp float alpha = clamp(0.5 - distanceToEdge, 0.0, 1.0) * qt_Opacity;
            highp vec2 extent = px + 2.0 * bleed;
            highp vec2 uv = (qt_TexCoord0 * px + bleed) / extent;
            lowp vec3 frost = blurMenu(uv, vec2(0.0, 2.2 / extent.y));
            lowp float luma = dot(frost, vec3(0.213, 0.715, 0.072));
            lowp vec3 fill = dark ? vec3(0.095 + 0.24 * luma) + 0.21 * (frost - luma) :
                vec3(0.43 + 0.40 * luma) + 0.27 * (frost - luma);
            gl_FragColor = vec4(fill * alpha, alpha);
        }"
}
