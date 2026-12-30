import QtQuick 2.9

// The shelf renders the glass into a layer. Setup already has a glass surface.
ShaderEffect {
    property variant source
    property rect sampleArea: Qt.rect(0, 0, 1, 1)
    width: 54; height: 21
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform highp vec4 sampleArea;
        uniform lowp float qt_Opacity;
        void main() {
            lowp vec3 glass = texture2D(source, sampleArea.xy + qt_TexCoord0 * sampleArea.zw).rgb;
            lowp float luma = dot(glass, vec3(0.213, 0.715, 0.072));
            lowp float chroma = max(glass.r, max(glass.g, glass.b)) - min(glass.r, min(glass.g, glass.b));
            lowp float light = 0.368 + 0.74 * luma + 0.19 * chroma;
            lowp vec3 ink = clamp(vec3(light) + 1.22 * (glass - luma), 0.0, 1.0);
            highp vec2 p = qt_TexCoord0 * vec2(54.0, 21.0);
            highp vec2 v = vec2(abs(p.x - 27.0), p.y - 5.0);
            highp vec2 arm = vec2(24.0, 9.0);
            highp float dist = length(v - arm * clamp(dot(v,arm) / dot(arm,arm), 0.0, 1.0));
            lowp float alpha = qt_Opacity * clamp(3.5 - dist, 0.0, 1.0);
            gl_FragColor = vec4(ink, 1.0) * alpha;
        }"
}
