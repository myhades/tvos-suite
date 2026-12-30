import QtQuick 2.9
import "../../design/materials"
import "../../design/materials/MenuBlur.js" as MenuBlur
import "../../design/materials/GlassLighting.js" as Lighting
import "../../design/materials/MaterialStyles.js" as Styles
import "../../design/materials/Dither.js" as Dither

Item {
    id: panel
    property Item backdrop
    readonly property alias surface: face
    readonly property var material: Styles.setup
    // Composite the controls and the glass before fading the whole window.
    layer.enabled: opacity < 1 && visible
    layer.smooth: true
    GlassSample {
        id: sample
        sceneSource: panel.backdrop
        blurInset: 52
        // Fade the resolved glass with the window. Animating the kernel as
        // well delays the visible blur and leaves a sharp frame under the rim.
        blurScale: panel.material.blur
        kernel: MenuBlur.dialogShader
        captureRect: Qt.rect(panel.x - blurInset, panel.y - blurInset,
                             panel.width + 2 * blurInset, panel.height + 2 * blurInset)
    }
    ShaderEffect {
        id: face
        // All rows sample this single composited face, never their own text or shadows.
        layer.enabled: true
        layer.smooth: true
        anchors.fill: parent
        property variant source: sample
        property variant sharp: sample.sharp
        property real band: panel.material.band
        property real bend: panel.material.bend
        property real clarity: panel.material.rimClarity
        property real rimGain: panel.material.rimGain
        property real rimWidth: panel.material.rimWidth
        readonly property real rimExtent: 3.5*rimWidth
        property vector3d tone: panel.material.tone
        property size extent: Qt.size(width, height)
        property size blurExtent: Qt.size(sample.captureRect.width, sample.captureRect.height)
        property real blurInset: sample.blurInset
        property real blurScale: sample.blurScale
        fragmentShader: "
            uniform sampler2D source;
            uniform sampler2D sharp;
            uniform highp float band;
            uniform highp float bend;
            uniform lowp float clarity;
            uniform highp float rimGain;
            uniform highp float rimWidth;
            uniform highp float rimExtent;
            uniform mediump vec3 tone;
            varying highp vec2 qt_TexCoord0;
            uniform highp vec2 extent;
            uniform highp float blurScale;
            uniform lowp float qt_Opacity;
            " + MenuBlur.dialogShader + Lighting.shader + Lighting.panelTone + Lighting.controlRim + Dither.shader + "
            void main() {
                highp vec2 p = (qt_TexCoord0 - 0.5) * extent;
                highp vec3 edge = continuousContour(abs(p) - extent*0.5 + 89.0, vec2(89.0), vec2(3.0), sign(p));
                lowp float a = clamp(0.5 - edge.z, 0.0, 1.0)*qt_Opacity;
                if (a <= 0.0) { gl_FragColor = vec4(0.0); return; }
                highp float depth = max(-edge.z, 0.0);
                highp vec2 uv = 0.5 + (p - edge.xy*glassBend(depth,band,bend))/blurExtent;
                mediump vec3 ground = blurMenu(uv,vec2(0.0,blurScale/blurExtent.y));
                mediump vec3 body = transmitPanel(ground,tone);
                if (depth < rimExtent) {
                    // Align the power tile's lower arcs to the taller panel.
                    highp vec2 tile = vec2(p.x,p.y-.5*(extent.y-extent.x));
                    highp vec3 rim = controlRim(tile,edge.xy,depth,89.0,1.0,1.0,rimGain,rimWidth,true);
                    mediump vec3 reflection = controlReflection(body,ground,texture2D(sharp,uv).rgb,clarity);
                    body = mix(body,reflection,rim.x*rim.z);
                }
                gl_FragColor = ditherSdr(vec4(clamp(body,0.0,1.0)*a,a));
            }"
    }
}
