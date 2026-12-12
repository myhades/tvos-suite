import QtQuick 2.9

ShaderEffect {
    property size viewport
    property real hiddenAbove
    property real hiddenBelow
    property bool fadeLeft
    property real leftCenter
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform highp vec2 viewport;
        uniform highp float hiddenAbove;
        uniform highp float hiddenBelow;
        uniform highp float leftCenter;
        uniform bool fadeLeft;
        uniform lowp float qt_Opacity;
        void main() {
            highp vec2 uv = qt_TexCoord0;
            highp vec2 p = uv * viewport;
            // The scrolling text loses contrast across the band while its strokes stay sharp.
            const highp float band = 90.0;
            highp float top = p.y / clamp(hiddenAbove, 0.001, band);
            highp float bottom = (viewport.y - p.y) / clamp(hiddenBelow, 0.001, band);
            highp float alpha = clamp(min(top, bottom), 0.0, 1.0);
            if (fadeLeft) {
                highp float t = clamp((p.x - leftCenter + 56.0) / 112.0, 0.0, 1.0);
                alpha *= mix(t, smoothstep(0.0, 1.0, t), 0.2);
            }
            gl_FragColor = texture2D(source, uv) * (alpha * qt_Opacity);
        }"
}
