import QtQuick 2.9
import "../../ui"
import "MaterialStyles.js" as Styles
import "GlassLighting.js" as Lighting
import "MenuBlur.js" as MenuBlur
import "Dither.js" as Dither

ShaderEffect {
    readonly property bool solidPanel: Accessibility.opaque
    readonly property bool strongInk: Accessibility.contrast
    id: surface
    property Item sceneSource
    property Item foreground
    property point inkOrigin
    // Equal RGB lift over the glass, as in SetupBody. The lock banner
    // measures about 165–170 levels on dark glass, the doorbell about 80.
    property real inkGain: 0.67
    property real inkOpacity: 1
    // Sample only the secondary line. A second pass under opaque text
    // changes the coverage of its antialiased edges.
    property variant ink: inkMask
    readonly property bool hasInk: hasScene && !!foreground && foreground.width > 0 && foreground.height > 0
    readonly property rect inkArea: hasInk && foreground
        ? Qt.rect(inkOrigin.x, inkOrigin.y, foreground.width, foreground.height)
        : Qt.rect(0, 0, 0, 0)
    ShaderEffectSource {
        id: inkMask
        visible: false
        smooth: true
        hideSource: surface.hasInk
        // Keep the small key glyph sharp.
        readonly property int density: surface.inkArea.height <= 40 ? 3 : 2
        textureSize: hideSource ? Qt.size(Math.ceil(surface.inkArea.width * density),
                                          Math.ceil(surface.inkArea.height * density)) : Qt.size(0, 0)
        sourceItem: surface.hasInk ? surface.foreground : null
    }
    property point sceneOrigin
    property real sceneScale: 1
    property real radius
    property bool joinedTop: false
    readonly property real bleed: Math.ceil(Math.max(14 * spread, band))
    property size px: Qt.size(width, height)
    // Keep a right-aligned expanding capsule on one fixed-size pair of textures.
    property size sampleSize:px
    property variant source: sample
    readonly property variant sharp: sample.sharp
    readonly property real transmission: Styles.notification.transmission
    readonly property bool hasScene: !!sceneSource
    readonly property real spread: Styles.notification.blurScale
    readonly property vector3d tone: Styles.notification.tone
    readonly property vector3d colourTone: Styles.notification.colourTone
    readonly property real highlightLimit: Styles.notification.highlightLimit
    readonly property real band: Math.min(radius, Styles.notification.band)
    readonly property real bend: Math.min(radius, Styles.notification.bend)
    GlassSample {
        id: sample
        sceneSource: surface.sceneSource
        blurScale: surface.spread * surface.sceneScale
        captureRect: Qt.rect(surface.sceneOrigin.x - (surface.bleed+surface.sampleSize.width-surface.width) * surface.sceneScale,
                             surface.sceneOrigin.y - surface.bleed * surface.sceneScale,
                             (surface.sampleSize.width + 2 * surface.bleed) * surface.sceneScale,
                             (surface.sampleSize.height + 2 * surface.bleed) * surface.sceneScale)
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform sampler2D sharp;
        uniform lowp float transmission;
        uniform highp vec2 px;
        uniform highp vec2 sampleSize;
        uniform highp float radius;
        uniform highp float bleed;
        uniform highp float spread;
        uniform highp float band;
        uniform highp float bend;
        uniform mediump vec3 tone;
        uniform mediump vec3 colourTone;
        uniform lowp float highlightLimit;
        uniform sampler2D ink;
        uniform bool hasInk;
        uniform lowp float inkOpacity;
        uniform mediump float inkGain;
        uniform highp vec4 inkArea;
        uniform lowp float qt_Opacity;
        uniform bool solidPanel;
        uniform bool strongInk;
        uniform bool hasScene;
        uniform bool joinedTop;
        " + MenuBlur.shader + Lighting.shader + Lighting.panelTone + Dither.shader + "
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
                if (!solidPanel) alpha *= 0.88;
                gl_FragColor = vec4(vec3(0.20) * alpha, alpha);
                return;
            }
            highp vec2 extent = sampleSize + 2.0 * bleed;
            highp vec2 normal = glassNormal(edge, sign(delta));
            highp vec2 uv = (p + vec2(sampleSize.x-px.x,0.0) + bleed) / extent;
            highp vec2 ray = uv - normal * glassBend(max(d, 0.0), band, bend) / extent;
            // Both paths use the same refracted coordinates, including around the caps.
            mediump vec3 frost = blurMenu(ray, vec2(0.0, spread / extent.y));
            mediump vec3 detail = texture2D(sharp, ray).rgb;
            // Spread coloured point lights without tracing a second, sharp outline.
            mediump float peak = max(frost.r, max(frost.g, frost.b)) - min(frost.r, min(frost.g, frost.b));
            mediump float diffuse = smoothstep(0.19, 0.36, peak);
            mediump vec3 art = mix(frost, detail, transmission * (1.0 - diffuse));
            mediump float luma = panelLuma(art);
            mediump float saturation = max(art.r, max(art.g,art.b)) - min(art.r, min(art.g,art.b));
            // Retail 35: the blue aerial retains the same chroma gain as
            // the neutral banner. The doorbell footer has its own grade.
            mediump float colour = joinedTop ? smoothstep(0.09, 0.20, saturation) : 0.0;
            mediump vec3 col = transmitPanel(art, mix(tone, colourTone, colour));
            mediump float shadow = 1.0 - smoothstep(0.0, 0.10, luma);
            col += shadow * ((art - vec3(luma)) * 0.9 - 0.062);
            // Return local glints to the frost without brightening a solid poster.
            if (diffuse > 0.0) {
                highp vec2 offset = vec2(band / extent.x, 0.0);
                mediump vec3 surround = 0.5 * (texture2D(source, ray - offset).rgb
                                             + texture2D(source, ray + offset).rgb);
                mediump float glint = smoothstep(0.01, 0.16, panelLuma(frost - surround));
                col += frost * diffuse * 0.72 * glint * (1.0 - smoothstep(0.24, 0.72, luma));
            }
            // Keep white notification copy legible over light backgrounds.
            mediump float shoulder = 0.62;
            mediump float range = highlightLimit - shoulder;
            mediump float excess = max(0.0, panelLuma(col) - shoulder);
            col += range * (1.0 - exp(-excess / range)) - excess;
            if (solidPanel) col = vec3(.16);
            if (strongInk) col *= .62;
            if (hasInk) {
                highp vec2 pos = (p - inkArea.xy) / max(inkArea.zw, vec2(1.0));
                if (all(greaterThanEqual(pos,vec2(0.0))) && all(lessThan(pos,vec2(1.0)))) {
                    mediump float coverage = texture2D(ink, pos).a * inkOpacity;
                    // Retain contrast on dark glass and separation from white titles
                    // on bright glass. Limit the ink before antialiasing the glyph.
                    mediump float room = 1.0 - panelLuma(col);
                    mediump float lift = clamp(strongInk ? .9 : inkGain, 0.40 * room, 0.82 * room);
                    // Recover faint colour from the blur, not the sharp texture's
                    // compression noise. Leave saturated highlights alone.
                    mediump vec3 tint = frost - vec3(panelLuma(frost));
                    mediump float tintGain = (solidPanel ? 0.0 : 6.5) * shadow * (1.0 - smoothstep(0.02, 0.05, peak));
                    col = mix(col, clamp(col + lift + tint * tintGain, 0.0, 1.0), coverage);
                }
            }

            if (joinedTop && d < 9.0) {
                // The doorbell footer has a fine line around the corners and a
                // wider reflection rolling inward along its lower edge.
                highp float facing = smoothstep(0.33, 0.94, normal.y);
                highp float depth = d - mix(0.55, 1.10, facing);
                highp float lip = exp(-1.35 * depth * depth);
                highp float glow = (1.0 - smoothstep(0.0, 8.95, d))
                                   * smoothstep(0.0, 0.85, d);
                // Let the straight edge pick up the local glass colour.
                // Keep the narrow specular rim on the curved sides only.
                mediump float reflection = 0.116 * (1.0-facing) * lip
                    + facing * glow * mix(0.035, 0.115, smoothstep(0.06, 0.35, panelLuma(frost)));
                mediump vec3 hue = frost / max(0.08, max(frost.r, max(frost.g, frost.b)));
                mediump vec3 tint = mix(vec3(1.0), hue, 0.8 * facing);
                col += tint * reflection * (1.0 - 0.60 * smoothstep(0.34, 0.80, luma));
            } else if (d < 3.25) {
                highp float top = 1.0 - smoothstep(0.65 + 0.52 * smoothstep(0.06,0.32,saturation), 2.55, d);
                // The lower lip fades within two points on all three Retail backgrounds.
                highp float bottom = mix(.36, .46, smoothstep(.16,.33,luma))
                                   * (1.0 - smoothstep(.38,2.1,d));
                highp float reflection = mix(0.025 * (1.0 - smoothstep(0.5,1.8,d)),
                                             normal.y < 0.0 ? top : bottom, pow(abs(normal.y), 3.0));
                mediump vec3 tint = (art - vec3(luma)) * mix(.2, 1.5, smoothstep(.08,.38,saturation));
                tint += vec3(.04 * smoothstep(.16,.55,luma));
                mediump vec3 incident = texture2D(source, uv + normal * band * 0.75 / extent).rgb;
                tint += max(incident - art, vec3(0.0)) * (1.0 - smoothstep(0.08, 0.30, luma));
                mediump vec3 highlight = vec3(.181 + .12 * luma) + tint;
                col += min(highlight, (1.0-col)*.81) * reflection;
            }
            gl_FragColor = ditherSdr(vec4(clamp(col, 0.0, 1.0), 1.0) * alpha);
        }"
}
