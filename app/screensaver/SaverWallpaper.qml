import QtQuick 2.9
import "../design/materials/Dither.js" as Dither

ShaderEffect {
    property variant source
    property color base: "#1c1c1c"
    property real pickerMix: 0
    visible: !!source
    anchors.fill: parent
    readonly property string grade: "
        highp vec3 settingsColor(highp vec3 c, highp vec3 baseColor) {
            highp float luma = dot(c, vec3(.2126, .7152, .0722));
            // Preserve colour variation without dragging the entire surface toward the photo.
            highp float light = smoothstep(.1, .7, baseColor.g);
            highp float tone = (luma - .45) * mix(.16, .26, light) + mix(.04, -.015, light);
            // Roll off strong colours without flattening muted gradients.
            highp float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
            highp float excess = max(chroma - .22, 0.);
            highp float gain = 1. - excess * excess / max(.001, chroma * (excess + .16));
            return baseColor + tone + (c - luma) * mix(.16, .22, light) * gain;
        }"
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform lowp float qt_Opacity;
        uniform lowp vec4 base;
        uniform highp float pickerMix;
        " + Dither.shader + grade + "
        void main() {
            highp vec3 c = texture2D(source, qt_TexCoord0).rgb;
            gl_FragColor = ditherSdr(vec4(mix(settingsColor(c, base.rgb), c, pickerMix), 1.) * qt_Opacity);
        }"
}
