import QtQuick 2.9
import "../../ui"
import "MaterialStyles.js" as Styles
import "GlassLighting.js" as Lighting
import "MenuBlur.js" as Blur
import "Dither.js" as Dither

ShaderEffect {
    readonly property bool solidPanel: Accessibility.opaque
    readonly property bool strongInk: Accessibility.contrast
    id: pill
    property Item scene
    property point origin
    property real sampleScale: 1
    readonly property size px: Qt.size(width, height)
    readonly property real band: height * 0.5 * Styles.status.bandPerRadius
    readonly property real bend: height * 0.5 * Styles.status.bendPerRadius
    readonly property vector3d tone: Styles.status.tone
    readonly property rect crop: Qt.rect(origin.x-16, origin.y-16, width*sampleScale+32, height*sampleScale+32)
    property variant source: filtered
    readonly property real texel: Styles.status.blurScale / filtered.textureSize.height
    GlassSample {
        id: filtered
        sceneSource: pill.scene
        captureRect: pill.crop
        blurScale: Styles.status.blurScale
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform highp vec2 px;
        uniform highp vec2 origin;
        uniform highp vec4 crop;
        uniform highp float sampleScale;
        uniform highp float band;
        uniform highp float bend;
        uniform highp float texel;
        uniform mediump vec3 tone;
        uniform sampler2D source;
        uniform lowp float qt_Opacity;
        uniform bool solidPanel;
        uniform bool strongInk;
        " + Lighting.shader + Lighting.panelTone + Blur.shader + Dither.shader + "
        void main() {
            highp vec2 p=qt_TexCoord0*px, halfSize=px*0.5;
            highp vec2 q=abs(p-halfSize)-halfSize+halfSize.y;
            highp float d=-roundDistance(q,halfSize.y);
            lowp float coverage=clamp(d+0.5,0.0,1.0);
            if (coverage<=0.0) { gl_FragColor=vec4(0.0); return; }
            highp vec2 n=glassNormal(q,sign(p-halfSize));
            highp vec2 ray=origin+sampleScale*(p-n*glassBend(max(d,0.0),band,bend));
            mediump vec3 art=blurMenu((ray-crop.xy)/crop.zw,vec2(0.0,texel));
            mediump float luma=panelLuma(art);
            mediump vec3 chroma=art-vec3(luma);
            mediump vec3 body=transmitPanel(art,tone);
            // The two flat reflections fade around the caps. Their hue follows
            // the refracted image, including on a bright or saturated poster.
            mediump float saturation=max(art.r,max(art.g,art.b))-min(art.r,min(art.g,art.b));
            highp float top=1.0-smoothstep(0.65+0.52*smoothstep(0.06,0.32,saturation),2.55,d);
            highp float bottom=mix(0.39,0.235,smoothstep(0.18,0.85,luma))
                              *(1.0-smoothstep(0.50,1.80,d));
            highp float reflection=mix(0.025*(1.0-smoothstep(0.5,1.8,d)),
                                      n.y<0.0 ? top : bottom,pow(abs(n.y),3.0));
            mediump vec3 light=vec3(0.181+0.12*luma)+1.80*chroma;
            mediump vec3 color=clamp(body+light*reflection,0.0,1.0);
            gl_FragColor=ditherSdr(vec4(solidPanel ? vec3(.16) : strongInk ? color*.62 : color,1.0)*coverage*qt_Opacity);
        }"
}
