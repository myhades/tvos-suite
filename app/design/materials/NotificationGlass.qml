import QtQuick 2.9
import "MaterialStyles.js" as Styles
import "GlassLighting.js" as Lighting
import "MenuBlur.js" as MenuBlur

ShaderEffect {
    id: surface
    property Item sceneSource
    property Item foreground
    // Capture only the ink. The original text stays on screen at native resolution.
    property variant ink: inkMask
    readonly property bool hasInk: !!foreground && hasScene
    ShaderEffectSource {
        id: inkMask
        visible: false
        smooth: true
        sourceItem: surface.hasInk ? surface.foreground : null
        sourceRect: Qt.rect(sourceItem ? -sourceItem.x : 0, 0, surface.width, surface.height)
    }
    property point sceneOrigin
    property real sceneScale: 1
    property real radius
    property bool joinedTop: false
    readonly property real bleed: Math.ceil(Math.max(14 * spread, reflectionReach, lightSpan))
    property size px: Qt.size(width, height)
    property variant source: sample
    readonly property bool hasScene: !!sceneSource
    readonly property real spread: Styles.notification.blurScale
    readonly property vector3d tone: Styles.notification.tone
    readonly property vector3d shadowTone: Styles.notification.shadowTone
    readonly property real highlightLimit: Styles.notification.highlightLimit
    readonly property real band: Styles.notification.band
    readonly property real bend: Styles.notification.bend
    readonly property real rimGain: Styles.notification.rimGain
    readonly property real lightSpan: Styles.notification.lightSpan
    readonly property real reflectionReach: Styles.notification.reflectionReach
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
        uniform highp vec2 px;
        uniform highp float radius;
        uniform highp float bleed;
        uniform highp float spread;
        uniform highp float band;
        uniform highp float bend;
        uniform highp float lightSpan;
        uniform highp float reflectionReach;
        uniform mediump vec3 tone;
        uniform mediump vec3 shadowTone;
        uniform lowp float highlightLimit;
        uniform sampler2D ink;
        uniform bool hasInk;
        uniform lowp float rimGain;
        uniform lowp float qt_Opacity;
        uniform bool hasScene;
        uniform bool joinedTop;
        " + MenuBlur.shader + Lighting.shader + Lighting.panelTone + "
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
            highp float fold = 1.0 - clamp(d / band, 0.0, 1.0);
            highp vec2 ray = uv - normal * bend * fold * fold / extent;
            mediump vec3 art = blurMenu(ray, vec2(0.0, spread / extent.y));
            mediump float luma = panelLuma(art);
            mediump vec3 response = mix(tone, shadowTone, exp(-12.0 * luma));
            mediump vec3 col = transmitPanel(art, response);
            mediump float chroma = max(max(art.r, art.g), art.b) - min(min(art.r, art.g), art.b);
            // Preserve saturated point lights without brightening solid backgrounds.
            highp vec2 offset = vec2(lightSpan / extent.x, 0.0);
            mediump float surround = panelLuma(0.5 * (texture2D(source, ray - offset).rgb
                                                     + texture2D(source, ray + offset).rgb));
            mediump float glow = smoothstep(0.38, 0.76, chroma) * smoothstep(0.10, 0.48, luma - surround);
            col += glow * (art * 0.52 - vec3(luma * 0.30));
            // Roll off bright backgrounds monotonically instead of flattening light greys.
            mediump float lift = 0.022 * smoothstep(0.54, 0.70, luma);
            mediump float shoulder = 0.62;
            mediump float range = highlightLimit - shoulder;
            mediump float excess = max(0.0, luma * tone.x + tone.z + lift - shoulder);
            mediump float correction = lift - excess + range * (1.0 - exp(-excess / range));
            // Keep the calibrated transmission for saturated lights behind the glass.
            mediump float saturated = smoothstep(0.25, 0.65, chroma);
            col = mix(col + correction, col * (1.0 - 0.32 * smoothstep(0.54, 0.93, luma)), saturated);
            if (hasInk && panelLuma(col) > 0.35) {
                mediump float light = smoothstep(0.35, 0.68, panelLuma(col));
                // Reinforce translucent secondary text under its original glyphs.
                mediump float coverage = texture2D(ink, qt_TexCoord0).a;
                col = mix(col, vec3(1.0), light * 0.68 * coverage * coverage);
            }

            // Only the thin lip reflects lights beyond the silhouette.
            if (d < 3.5) {
                mediump vec3 incident = texture2D(source, uv + normal * reflectionReach / extent).rgb;
                highp float lip = exp(-0.85 * (d - 0.72) * (d - 0.72));
                highp float facing = 0.04 + 0.96 * normal.y * normal.y;
                mediump float key = mix(0.055, 0.31, 0.5 - 0.5 * normal.y);
                mediump float exposure = panelLuma(incident);
                mediump vec3 tint = (incident - vec3(exposure)) * (1.0 - smoothstep(0.06, 0.42, exposure));
                mediump vec3 reflection = key + 0.94 * incident + 6.0 * tint;
                reflection = clamp(reflection, 0.0, 1.0);
                reflection = mix(reflection, vec3(0.12) + 0.25 * incident, smoothstep(0.12, 0.36, luma));
                reflection += 0.45 * (1.0 - saturated) * smoothstep(0.49, 0.75, luma) * max(0.0, -normal.y);
                mediump float gain = rimGain * (1.0 - 0.28 * max(0.0, normal.y));
                col += reflection * gain * facing * lip * (1.0 - col);
            }
            col = clamp(col, 0.0, 1.0);
            gl_FragColor = vec4(col * alpha, alpha);
        }"
}
