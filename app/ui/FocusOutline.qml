import QtQuick 2.9
import "../design/materials/GlassLighting.js" as Lighting

ShaderEffect {
    property real corner: 28
    property real thickness: 6
    property size extent: Qt.size(width, height)
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform highp vec2 extent;
        uniform highp float corner;
        uniform highp float thickness;
        uniform lowp float qt_Opacity;
        " + Lighting.contour + "
        void main() {
            highp vec2 p = (qt_TexCoord0-.5)*extent;
            highp float r = min(corner*1.46, min(extent.x,extent.y)*.5);
            highp float d = -continuousContour(abs(p)-extent*.5+r,vec2(r),vec2(2.9),sign(p)).z;
            // Match the artwork's continuous inner contour independently of
            // the outer one. A constant inset leaves gaps at these corners.
            highp float inner = (corner-thickness)*1.46;
            highp vec2 q = abs(p)-extent*.5+thickness+inner;
            highp float depth = -continuousContour(q,vec2(inner),vec2(2.9),sign(p)).z;
            lowp float alpha = smoothstep(-.5,.5,d)*(1.-smoothstep(1.0,2.0,depth));
            lowp float base = mix(.59,.40,qt_TexCoord0.y);
            lowp float lip = mix(.91,.64,qt_TexCoord0.y);
            gl_FragColor = vec4(vec3(mix(base,lip,smoothstep(-.45,.45,depth))),1.) * alpha * qt_Opacity;
        }"
}
