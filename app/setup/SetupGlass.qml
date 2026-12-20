import QtQuick 2.9
import "../design/materials"
import "../design/materials/MenuBlur.js" as MenuBlur
import "../design/materials/GlassLighting.js" as Lighting
import "../design/materials/Dither.js" as Dither

Item {
    id: panel
    property Item backdrop
    property real frost: 1
    property real glassOpacity: 1
    GlassSample {
        id: sample
        sceneSource: panel.backdrop
        blurInset: 52
        blurScale: panel.frost * .88
        kernel: MenuBlur.dialogShader
        captureRect: Qt.rect(panel.x - blurInset, panel.y - blurInset,
                             panel.width + 2 * blurInset, panel.height + 2 * blurInset)
    }
    ShaderEffect {
        anchors.fill: parent
        opacity:panel.glassOpacity
        property variant source: sample
        property size extent: Qt.size(width, height)
        property size blurExtent: Qt.size(sample.captureRect.width, sample.captureRect.height)
        property real blurInset: sample.blurInset
        property real blurScale: sample.blurScale
        fragmentShader: "
            uniform sampler2D source;
            varying highp vec2 qt_TexCoord0;
            uniform highp vec2 extent;
            uniform highp float blurScale;
            uniform lowp float qt_Opacity;
            " + MenuBlur.dialogShader + Lighting.shader + Lighting.panelTone + Lighting.alertRim + Dither.shader + "
            void main() {
                highp vec2 p = (qt_TexCoord0 - 0.5) * extent;
                highp vec3 edge = continuousContour(abs(p) - extent*0.5 + 89.0, vec2(89.0), vec2(3.0), sign(p));
                lowp float a = clamp(0.5 - edge.z, 0.0, 1.0)*qt_Opacity;
                if (a <= 0.0) { gl_FragColor = vec4(0.0); return; }
                highp float depth = max(-edge.z, 0.0);
                highp vec2 uv = 0.5 + (p - edge.xy*glassBend(depth,24.0,14.0))/blurExtent;
                mediump vec3 ground = blurMenu(uv,vec2(0.0,blurScale/blurExtent.y));
                mediump vec3 body = transmitPanel(ground,vec3(.80,.98,.02));
                body += vec3(.015,.006,.036);
                mediump vec3 lit = alertReflection(body,ground,edge.xy,depth,true);
                body = mix(body,lit,.43 + .42*max(-edge.y,0.0));
                gl_FragColor = ditherSdr(vec4(clamp(body,0.0,1.0)*a,a));
            }"
    }
}
