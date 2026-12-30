import QtQuick 2.9
import "../ui"
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/GlassLighting.js" as Lighting

// Sample the same live picture for every module, including during page and focus motion.
ShaderEffect {
    readonly property bool solidPanel: Accessibility.opaque
    readonly property bool strongInk: Accessibility.contrast
    id: plate
    property Item center
    property real motion
    property real radius: height / 2
    property real focusAmount: 0
    property real rimVisibility: 1
    property real nested: 0
    property bool continuous: false
    property bool powerRim: false
    property real cornerProgress: continuous ? 1 : 0
    property bool fromPill: false
    property point start: { motion; x; y; return mapToItem(center, 0, 0); }
    property point end: { motion; width; height; return mapToItem(center, width, height); }
    property size px: Qt.size(width,height)
    property variant sharp: center.backdrop.sharp
    property variant soft: center.backdrop.soft
    property bool shortcut: false
    property bool pictureControl: false
    property var material: pictureControl ? Styles.pictureControls : Styles.control
    readonly property real rimBand: material.band
    readonly property real rimBend: material.bend
    readonly property real rimGain: material.rimGain
    readonly property real rimWidth: material.rimWidth
    readonly property real rimClarity: material.rimClarity
    readonly property real flatRimOpacity: material.flatRimOpacity
    readonly property vector3d tone: material.tone
    readonly property vector3d nestedTone: Styles.control.nestedTone
    property vector3d scrim: Styles.centerScrim
    readonly property real transmissionAmount: material.transmission
    property real blurProgress: center.reveal
    property bool sampled: center.sampledBackground
    property real sampleMix: center.backdrop.sampleMix
    property rect sampleRect: center.backdrop.sampleRect
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform highp float rimBand;
        uniform highp float rimBend;
        uniform highp float rimGain;
        uniform highp float rimWidth;
        uniform lowp float rimClarity;
        uniform lowp float flatRimOpacity;
        uniform highp vec3 tone;
        uniform highp vec3 nestedTone;
        uniform highp vec3 scrim;
        uniform highp float transmissionAmount;
        uniform lowp float qt_Opacity;
        uniform bool solidPanel;
        uniform bool strongInk;
        uniform highp vec2 px;
        uniform highp vec2 start;
        uniform highp vec2 end;
        uniform highp float radius;
        uniform highp vec4 sampleRect;
        uniform highp float focusAmount;
        uniform lowp float rimVisibility;
        uniform highp float nested;
        uniform bool continuous;
        uniform bool powerRim;
        uniform bool shortcut;
        uniform bool pictureControl;
        uniform highp float cornerProgress;
        uniform bool fromPill;
        uniform bool sampled;
        uniform lowp float sampleMix;
        uniform lowp float blurProgress;
        uniform sampler2D sharp;
        uniform sampler2D soft;
        " + Lighting.shader + Lighting.panelTone + Lighting.controlRim + "
        void main() {
            highp vec2 p = (qt_TexCoord0-0.5)*px;
            bool pill = !continuous && px.x>px.y+1.0;
            highp vec2 radii=vec2(radius);
            highp vec2 powers=vec2(mix(2.0,2.93,cornerProgress));
            if (pill || fromPill) {
                // The long button eases into its straight top over ~78 px at 96 px high.
                radii=mix(vec2(min(px.x*0.5,1.64*radius),0.947*radius),radii,cornerProgress);
                powers=mix(vec2(4.2,1.6),powers,cornerProgress);
            }
            highp vec2 q=abs(p)-0.5*px+radii;
            highp vec2 n;
            highp float d;
            if (!pill && !fromPill && cornerProgress<=0.0) {
                d=roundDistance(q,radius);
                n=glassNormal(q,sign(p));
            } else {
                highp vec3 contour=continuousContour(q,radii,powers,sign(p));
                d=contour.z;
                n=contour.xy;
            }
            lowp float a=clamp(0.5-d,0.0,1.0)*qt_Opacity;
            if (a<=0.0) { gl_FragColor=vec4(0.0); return; }
            highp float depth=max(0.0,-d);
            if (solidPanel && shortcut) {
                // Solid shortcut rows keep their edge lighting over the dark backing.
                highp vec3 rim=controlRim(p,n,depth,radius,cornerProgress,rimVisibility,rimGain,rimWidth,powerRim);
                lowp float level=(strongInk ? .16 : .055)+(pill ? .02 : 0.);
                level=mix(level,1.,rim.x*rim.z*.23);
                gl_FragColor=vec4(vec3(mix(level,.955,focusAmount)),1.)*a;
                return;
            }
            if (solidPanel) {
                lowp float level = mix((strongInk ? .08 : .19)+nested*.08, 1., focusAmount);
                gl_FragColor = vec4(vec3(level),1.)*a;
                return;
            }
            highp vec2 screen = mix(start,end,qt_TexCoord0);
            bool hasBackdrop = sampleMix > 0.0;
            highp vec2 ray;
            lowp vec3 frosted = vec3(0.0);
            if (hasBackdrop) {
                ray = (screen - sampleRect.xy - n * glassBend(depth,rimBand,rimBend)) / sampleRect.zw;
                // Small PiP lenses gather light across the face. Keep the
                // highlight at the physical edge, independent of the fill.
                if (pictureControl && !pill) {
                    highp vec2 centre = ((start+end)*.5-sampleRect.xy)/sampleRect.zw;
                    ray = mix(centre,ray,.20);
                }
                frosted = texture2D(soft,ray).rgb;
                if (shortcut) {
                    // Keep the underlying settings labels out of the trailing value.
                    highp vec2 stepUV=vec2(23.,17.)/sampleRect.zw;
                    frosted=(2.*frosted+texture2D(soft,ray+stepUV).rgb+texture2D(soft,ray-stepUV).rgb
                            +texture2D(soft,ray+vec2(stepUV.x,-stepUV.y)).rgb
                            +texture2D(soft,ray+vec2(-stepUV.x,stepUV.y)).rgb)/6.;
                }
                if (blurProgress<1.0)
                    frosted = mix(texture2D(sharp,ray).rgb,frosted,blurProgress);
            }
            lowp float luma = panelLuma(frosted);
            mediump vec3 grade = mix(tone, nestedTone, nested);
            lowp vec3 body = clamp(transmitPanel(frosted,grade), 0.0, 1.0);
            lowp vec3 selected=clamp(vec3(0.922)+0.18*frosted-0.02*luma,0.0,1.0);
            if (shortcut && strongInk)
                body=clamp(body+.09,.15,.57);
            if (pictureControl) {
                if (pill) body *= .84;
                else {
                    lowp float lift = smoothstep(.16,.42,luma);
                    body = clamp(body + mix(-.057*smoothstep(.0,.13,luma),.09,lift),0.,1.);
                }
                selected = vec3(.912,.91,.922)+.045*frosted;
            }
            if (depth<3.5*rimWidth) {
                highp vec3 rim=controlRim(p,n,depth,radius,cornerProgress,rimVisibility,rimGain,rimWidth,powerRim);
                highp float strength=rim.x, thickness=rim.y, lip=rim.z;
                mediump vec3 reflection = vec3(1.0);
                highp float reflectionOpacity = lip*strength*flatRimOpacity;
                if (hasBackdrop) {
                    reflection = controlReflection(body,frosted,texture2D(sharp,ray).rgb,rimClarity);
                    reflectionOpacity = lip*strength;
                }
                if (pictureControl) {
                    reflection = mix(vec3(1.),frosted,.16);
                    reflectionOpacity = rimVisibility*(.075 + .17*max(0.,-n.y))*(1.-smoothstep(.45,2.4,depth));
                }
                body = clamp(mix(body,reflection,reflectionOpacity),0.0,1.0);
                selected=mix(selected,vec3(1.0),strength*rimCoverage(depth,thickness));
            }
            lowp float materialAlpha = 1.0;
            highp vec3 ink = mix(strongInk && !shortcut ? body*.56 : body,selected,focusAmount);
            if (sampled && hasBackdrop && !shortcut) {
                // Let the graphics plane carry actual background information through
                // the glass. Subtract the expected underlying contribution to keep its tint.
                // The lip has its own reflected colour. Blending the app through
                // it caps bright channels at the remaining premultiplied alpha.
                // Let the reflection own the lip and restore transmission inside.
                highp float transmission=transmissionAmount*(1.0-focusAmount)
                                         *smoothstep(0.0,rimBand,depth);
                highp float shade=1.0-mix(scrim.x,scrim.y,clamp(screen.y/scrim.z,0.,1.));
                materialAlpha-=transmission;
                ink=clamp(ink-transmission*shade*frosted,vec3(0.),vec3(materialAlpha));
            }
            gl_FragColor=vec4(ink,materialAlpha)*a;
        }"
}
