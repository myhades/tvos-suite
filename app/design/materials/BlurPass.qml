import QtQuick 2.9

// Dual filtering. The down pass preserves local energy, the up pass blends adjacent footprints.
ShaderEffectSource {
    id: pass
    property var inputTexture
    property bool up: false
    property real spread: 1
    // Same channel order as transmitPanel, with lift scaled by premultiplied alpha.
    property vector3d grade: Qt.vector3d(1, 1, 0)
    smooth: true; visible: false
    sourceItem: filter
    ShaderEffect {
        id: filter
        width: pass.textureSize.width; height: pass.textureSize.height; visible: false
        property variant source: pass.inputTexture
        property size stepSize: Qt.size(pass.spread / Math.max(1, source.textureSize.width),
                                        pass.spread / Math.max(1, source.textureSize.height))
        property vector3d grade: pass.grade
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform highp vec2 stepSize;
            uniform mediump vec3 grade;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 uv = qt_TexCoord0;
                highp vec2 d = stepSize;
                mediump vec4 corners = texture2D(source, uv+d) + texture2D(source, uv-d)
                                    + texture2D(source, uv+vec2(d.x,-d.y)) + texture2D(source, uv+vec2(-d.x,d.y));
                " + (pass.up ? "
                mediump vec4 c = (2.0*corners + texture2D(source, uv+vec2(2.0*d.x,0.0))
                            + texture2D(source, uv-vec2(2.0*d.x,0.0)) + texture2D(source, uv+vec2(0.0,2.0*d.y))
                            + texture2D(source, uv-vec2(0.0,2.0*d.y))) / 12.0;" : "
                mediump vec4 c = (corners + 4.0 * texture2D(source, uv)) / 8.0;") + "
                mediump float y = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
                c.rgb = clamp(vec3(grade.x*y + grade.z*c.a) + grade.y*(c.rgb-y), 0.0, c.a);
                gl_FragColor = c * qt_Opacity;
            }"
    }
}
