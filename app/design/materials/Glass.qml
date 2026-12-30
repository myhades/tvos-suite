import QtQuick 2.9
import "../../ui"
import "MaterialStyles.js" as Styles
import "SceneSampling.js" as SceneSampling
import "GlassLighting.js" as Lighting
import "Dither.js" as Dither

/* Liquid Glass, as one fragment shader over the two backdrop scenes (back + front, crossfading by `fade`): the slab
   magnifies the sharp art a little (mag); within `band` px of its rounded rim the picture bends further inward,
   so lines bow where they cross the edge; the body fades to the frost over `edge` px;
   the art's own colour tints it; light from the top left catches the rim (a sharp highlight, a weaker reflection
   at the bottom right), with light and shade fading inward from the rim across the bevel.
   frosted = 1: the body and rim are all frost, as the backdrop behind is (the grid, the sectioned shelf); in
   between while that frost fades in. liquid = 0: a plain clear edge
   magnified 3.5% with a hairline glint. All per pixel, every frame. */
ShaderEffect {
    readonly property bool solidPanel: Accessibility.opaque
    readonly property bool strongInk: Accessibility.contrast
    id: glass
    property var material: Styles.dock
    // Screen position of this glass (the art inside lines up with the backdrop behind it).
    property real screenX: x
    property real screenY: y
    property real sampleScale: 1
    property variant sharpA
    property variant frostA
    property variant sharpB
    property variant frostB
    property real lightA: 1
    property real lightB: 1
    property real shiftA: 0
    property real shiftB: 0
    property real pageDirection: 0
    property real pageEdge: 0
    property real fade: 0
    property real radius: 66
    property real rightRadius: radius
    property real edge: material.bodyEdge
    property real liquid: material.refractive ? 1 : 0
    property real bodyFrost: material.bodyFrost
    property color bodyTint: material.tint
    property bool showRim: material.rimGain > 0
    readonly property real rimGain: material.rimGain
    readonly property real trim: material.trim
    property real frosted: material.frost || 0
    property real dark: material.darken
    property real band: material.band
    property real bend: material.bend
    property real mag: 1

    property size px: Qt.size(width, height)
    property point origin: Qt.point(screenX, screenY)

    blending: true
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform lowp float qt_Opacity;
        uniform bool solidPanel;
        uniform bool strongInk;
        uniform sampler2D sharpA;
        uniform sampler2D frostA;
        uniform sampler2D sharpB;
        uniform sampler2D frostB;
        uniform lowp float fade;
        uniform highp float pageDirection;
        uniform highp float pageEdge;
        uniform highp vec2 px;
        uniform highp vec2 origin;
        uniform highp float sampleScale;
        uniform highp float radius;
        uniform highp float rightRadius;
        uniform highp float edge;
        uniform lowp float liquid;
        uniform lowp float bodyFrost;
        uniform lowp vec4 bodyTint;
        uniform bool showRim;
        uniform lowp float rimGain;
        uniform highp float trim;
        uniform lowp float frosted;
        uniform lowp float dark;
        uniform highp float band;
        uniform highp float bend;
        uniform highp float mag;

        uniform lowp float lightA;
        uniform lowp float lightB;
        uniform highp float shiftA;
        uniform highp float shiftB;
        " + SceneSampling.shader + Lighting.shader + Dither.shader + "
        const highp vec2 SCREEN = vec2(1920.0, 1080.0);

        mediump vec3 blendScenes(mediump vec3 a, mediump vec3 b, highp float x) {
            return mix(a * lightA, b * lightB, shelfBlend(x, fade, pageEdge, pageDirection));
        }
        mediump vec3 sharpAt(highp vec2 s) {
            highp vec2 uv = clamp(s / SCREEN, 0.0, 1.0);
            return blendScenes(texture2D(sharpA, shelfUV(uv, shiftA)).rgb, texture2D(sharpB, shelfUV(uv, shiftB)).rgb, uv.x);
        }
        mediump vec3 frostAt(highp vec2 s) {
            highp vec2 uv = clamp(s / SCREEN, 0.0, 1.0);
            return blendScenes(texture2D(frostA, shelfUV(uv, shiftA)).rgb, texture2D(frostB, shelfUV(uv, shiftB)).rgb, uv.x);
        }

        void main() {
            highp vec2 p = qt_TexCoord0 * px;
            highp vec2 c = px * 0.5;
            // Rounded-rectangle distance: negative inside; n = outward normal.
            highp float r = p.x < c.x ? radius : rightRadius;
            highp vec2 q = abs(p - c) - (c - vec2(r));
            highp float dist = roundDistance(q, r);
            highp vec2 n = glassNormal(q, sign(p - c));
            lowp float alpha = clamp(0.5 - dist, 0.0, 1.0);
            if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }
            if (solidPanel) {
                gl_FragColor = vec4(vec3(strongInk ? .09 : .23),1.)*alpha*qt_Opacity;
                return;
            }
            highp float d = max(0.0, -dist);              // depth inside the rim, px

            highp vec2 s = origin + p * sampleScale;                     // screen point under this pixel
            highp vec2 center = origin + c * sampleScale;
            highp vec2 ray;
            if (liquid > 0.5) {
                highp vec2 m = center + (s - center) / mag;
                ray = m - n * glassBend(d, band, bend) * sampleScale;
            } else {
                ray = center + (s - center) / 1.035;
            }
            mediump vec3 col = sharpAt(ray);
            mediump vec3 fr = frostAt(mix(s, ray, liquid * frosted));
            mediump vec3 transmitted = mix(col, fr, frosted);
            lowp float body = mix(bodyFrost * smoothstep(0.0, edge, d), 1.0, frosted);
            col = glassBody(col, fr, frostAt(center), body);
            col = mix(col, vec3(0.0), dark);
            col = col * (1.0 - bodyTint.a) + bodyTint.rgb;

            if (showRim && liquid > 0.5) {
                col = glassRim(col, transmitted * (1.0 - dark), n, d, trim, rimGain);
            } else if (showRim) {
                highp float lit = max(dot(n, vec2(-0.707107)), 0.0);
                col += vec3(0.05 * (1.0 - smoothstep(0.0, px.y * 0.4, p.y)));
                lowp float hair = 1.0 - smoothstep(0.75, 1.75, d);
                col += vec3(hair * mix(0.04, 0.34, lit));
            }
            gl_FragColor = ditherSdr(vec4(clamp(strongInk ? col*.72 : col, 0.0, 1.0), 1.0) * alpha * qt_Opacity);
        }
    "
}
