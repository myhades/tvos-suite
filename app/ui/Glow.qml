import QtQuick 2.9

// A halo in the icon's average colour, strongest along its sides and lower edge.
ShaderEffect {
    id: root
    property variant source
    property real radius: 28
    property real blur: 44
    property real strength: 0.3
    property real shapeW: 250
    property real shapeH: 150

    x: -blur
    y: -blur
    width: shapeW + 2 * blur
    height: shapeH + 2 * blur

    property size px: Qt.size(width, height)
    property size shape: Qt.size(shapeW, shapeH)

    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform sampler2D source;
        uniform highp vec2 px;
        uniform highp vec2 shape;
        uniform highp float radius;
        uniform highp float blur;
        uniform lowp float strength;
        void main() {
            lowp vec4 c = vec4(0.0);
            for (int i = 0; i < 4; i++)
                for (int j = 0; j < 4; j++)
                    c += texture2D(source, vec2((float(i) + 0.5) / 4.0, (float(j) + 0.5) / 4.0));
            c /= 16.0;
            // Unpremultiply, then lift dark icons a little so the glow stays a colour, not a shadow.
            lowp vec3 col = c.a > 0.01 ? c.rgb / c.a : vec3(0.0);
            highp vec2 p = qt_TexCoord0 * px - px * 0.5;
            highp vec2 q = abs(p) - (shape * 0.5 - vec2(radius));
            highp float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
            lowp float a = 1.0 - smoothstep(-blur * 0.3, blur, d);
            highp vec2 outside = max(q, 0.0);
            highp float up = p.y < 0.0 ? outside.y / max(length(outside), 0.001) : 0.0;
            gl_FragColor = vec4(col, 1.0) * a * a * strength * (1.0 - 0.50 * up) * qt_Opacity;
        }
    "
}
