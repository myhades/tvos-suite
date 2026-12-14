import QtQuick 2.9
import "MaterialStyles.js" as Styles
import "GlassLighting.js" as Lighting
import "MenuBlur.js" as MenuBlur

ShaderEffect {
    id: surface
    property Item sceneSource
    property point sceneOrigin
    property real sceneScale: 1
    property real radius
    property bool joinedTop: false
    readonly property real bleed: Math.ceil(14 * Styles.notification.blurScale + Styles.notification.bend)
    property size px: Qt.size(width, height)
    property variant source: sample
    property variant sharp: sample.sharp
    readonly property bool hasScene: !!sceneSource
    readonly property real spread: Styles.notification.blurScale
    readonly property real darken: Styles.notification.darken
    readonly property real brightDarken: Styles.notification.brightDarken
    readonly property real band: Styles.notification.band
    readonly property real bend: Styles.notification.bend
    readonly property real rimGain: Styles.notification.rimGain
    readonly property real bodyEdge: Styles.notification.bodyEdge
    readonly property real bodyFrost: Styles.notification.bodyFrost
    GlassSample {
        id: sample
        sceneSource: surface.sceneSource
        blurScale: surface.spread * surface.sceneScale
        captureRect: Qt.rect(surface.sceneOrigin.x - surface.bleed * surface.sceneScale,
                             surface.sceneOrigin.y - surface.bleed * surface.sceneScale,
                             (surface.width + 2 * surface.bleed) * surface.sceneScale,
                             (surface.height + 2 * surface.bleed) * surface.sceneScale)
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform sampler2D sharp;
        uniform highp vec2 px;
        uniform highp float radius;
        uniform highp float bleed;
        uniform highp float spread;
        uniform highp float band;
        uniform highp float bend;
        uniform highp float bodyEdge;
        uniform lowp float darken;
        uniform lowp float brightDarken;
        uniform lowp float rimGain;
        uniform lowp float bodyFrost;
        uniform lowp float qt_Opacity;
        uniform bool hasScene;
        uniform bool joinedTop;
        " + MenuBlur.shader + Lighting.shader + "
        void main() {
            highp vec2 p = qt_TexCoord0 * px;
            highp float extension = joinedTop ? 2.0 * radius : 0.0;
            highp vec2 halfSize = 0.5 * (px + vec2(0.0, extension));
            highp vec2 delta = p - halfSize + vec2(0.0, extension);
            highp vec2 edge = abs(delta) - halfSize + radius;
            highp float d = -roundDistance(edge, radius);
            lowp float alpha = clamp(d + 0.5, 0.0, 1.0) * qt_Opacity;
            if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }
            if (!hasScene) {
                alpha *= 0.88;
                gl_FragColor = vec4(vec3(0.20) * alpha, alpha);
                return;
            }
            highp vec2 extent = px + 2.0 * bleed;
            highp vec2 normal = glassNormal(edge, sign(delta));
            highp vec2 uv = (p + bleed) / extent;
            highp vec2 ray = uv - normal * glassBend(d, band, bend) / extent;
            lowp vec3 clear = texture2D(sharp, ray).rgb;
            lowp vec3 frost = blurMenu(uv, vec2(0.0, spread / extent.y));
            // Keep the sides frosted. Restoring sharp artwork around the entire rim
            // produces an outline even when very little light strikes that side.
            highp float facing = normal.y * normal.y;
            lowp float clarity = (0.10 + 0.90 * facing) * (1.0 - smoothstep(0.0, bodyEdge, d));
            lowp vec3 col = glassBody(clear, frost, texture2D(source, vec2(0.5)).rgb,
                                      bodyFrost * (1.0 - clarity));
            // Compress bright fills under white text without dimming the rim.
            lowp float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
            col *= 1.0 - mix(darken, brightDarken, smoothstep(0.36, 0.94, luma));
            lowp vec3 incident = mix(frost, clear, 0.60);
            lowp float exposure = dot(incident, vec3(0.2126, 0.7152, 0.0722));
            lowp float reflection = rimGain * (0.08 + 0.92 * facing) * (0.24 + 0.76 * sqrt(exposure));
            col = glassRim(col, incident, normal, d, 0.0, reflection);
            gl_FragColor = vec4(col * alpha, alpha);
        }"
}
