import QtQuick 2.9
import "../design/materials/GlassLighting.js" as Lighting
import "../design/materials/MaterialStyles.js" as Styles

// The portrait stays full size. Only reflected light is composited over it.
// Add Profile uses the Control Center lens, including its broader crescents.
ShaderEffect {
    property variant backdrop
    property point origin
    property real surfaceScale
    property bool portrait
    property real focusAmount
    readonly property real diameter:width
    readonly property real rimWidth:Styles.control.rimWidth
    readonly property real rimGain:Styles.control.rimGain
    readonly property real band:Styles.folderRim.band
    readonly property real bend:Styles.folderRim.bend
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D backdrop;
        uniform highp vec2 origin;
        uniform highp float surfaceScale;
        uniform highp float diameter;
        uniform highp float rimWidth;
        uniform highp float rimGain;
        uniform highp float band;
        uniform highp float bend;
        uniform bool portrait;
        uniform lowp float focusAmount;
        uniform lowp float qt_Opacity;
        " + Lighting.shader + Lighting.panelTone + Lighting.controlRim + "
        void main() {
            highp vec2 p = (qt_TexCoord0-.5)*diameter;
            highp float radius = diameter*.5;
            highp float depth = radius-length(p);
            if (depth < -.5 || (portrait && depth>2.)) {
                gl_FragColor=vec4(0.);
                return;
            }
            highp vec2 n = p/max(length(p),.001);
            highp vec2 ray = p+radius-n*glassBend(max(0.,depth),band,bend);
            mediump vec3 ground = texture2D(backdrop,(origin+ray*surfaceScale)/vec2(1920.,1080.)).rgb;
            // Keep optical widths in scene pixels as the focused tile grows.
            highp float inset = depth*surfaceScale;
            lowp float alpha = clamp(inset+.5,0.,1.)*qt_Opacity;
            mediump vec3 body;
            if (portrait) {
                // A narrow reflection on the image itself. Taper it to zero
                // at the sides without exposing the backdrop through the photo.
                highp float vertical = n.y*n.y;
                highp float width = mix(.65,n.y<0. ? 1.35 : 1.05,vertical);
                highp float lip = rimCoverage(inset,width);
                alpha *= lip*vertical*(n.y<0. ? .62 : .38);
                body = mix(vec3(1.),ground,.18);
            } else {
                highp vec3 rim = controlRim(p,n,inset,radius,0.,1.,rimGain,rimWidth,false);
                body = transmitPanel(ground,vec3(1.,1.05,.095));
                mediump vec3 reflected = controlReflection(body,ground,ground,0.);
                body = mix(body,reflected,rim.x*rim.z);
                mediump vec3 selected = vec3(.912,.91,.922)+.045*ground;
                body = mix(body,selected,clamp(focusAmount,0.,1.));
                // Sample one point for the entire glyph so it never changes ink mid-stroke.
                highp vec2 a=abs(p);
                highp vec2 stem=vec2(max(max(a.x,a.y)-diameter*.15,0.),min(a.x,a.y));
                highp float plus=clamp(.5+(diameter*.02-length(stem))*surfaceScale,0.,1.);
                if (plus>0.) {
                    mediump vec3 center=texture2D(backdrop,(origin+radius*surfaceScale)/vec2(1920.,1080.)).rgb;
                    lowp float restingInk = panelLuma(center)>.32 ? .04 : .8;
                    lowp float ink = mix(restingInk,.04,smoothstep(.22,.55,focusAmount));
                    body=mix(body,vec3(ink),plus);
                }
            }
            gl_FragColor = vec4(clamp(body,0.,1.)*alpha,alpha);
        }"
}
