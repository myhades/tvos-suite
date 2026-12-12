import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/GlassLighting.js" as Lighting
import "../design/materials/MenuBlur.js" as Blur
import "../design/motion/Curves.js" as Curves
import "../design/motion"
import "../controlcenter"
import "../design/materials"

Item {
    id: hud
    property Item sceneSource
    property real level: -1
    property bool cec: false
    property bool muted: false
    property int direction: 1
    property bool shown: false
    property double lastStep: 0
    property real pulse: 1
    property bool compact: false
    readonly property real narrow: compact ? Curves.progressAt(shrinkTiming, shrink.elapsed / shrinkTiming.duration) : 0
    property real slideStart: 74
    property real slideEnd: 74
    readonly property real slideTime: slide.duration > 0 ? slide.elapsed / slide.duration : 1
    readonly property real slideProgress: slideEnd === 0 ? Curves.progressAt(entryTiming, slideTime) : slideTime * slideTime
    readonly property real slideOffset: slideStart + (slideEnd - slideStart) * slideProgress
    readonly property bool drawing: shown || slide.running
    // Right-edge travel from the first visible frame, with camera zoom removed.
    readonly property var entryTiming: Curves.fromPoints([
        [0,0], [33,0.106], [67,0.303], [100,0.462], [133,0.606],
        [167,0.720], [200,0.795], [233,0.864], [267,0.909],
        [300,0.939], [333,0.962], [367,0.977], [400,0.985], [467,0.992], [500,1]
    ])
    readonly property var shrinkTiming: Curves.fromPoints([
        [0,0], [33,0.155], [67,0.343], [100,0.508], [133,0.641], [167,0.751],
        [200,0.829], [233,0.884], [267,0.917], [300,0.950], [367,0.983], [500,1]
    ])
    // At the scale of a resting 250 x 150 Home tile.
    readonly property real barWidth: 62 - 51.5 * narrow
    readonly property real rightInset: 12

    // A receiver may acknowledge a relative command without reporting a level.
    function confirmLevel(value, silenced) {
        if (isFinite(value) && value >= 0) level = Math.min(1, value);
        muted = silenced;
    }
    function step(value, delta, receiver, silenced, pending) {
        var now = Date.now();
        var hidden = !drawing;
        var opening = !shown;
        if (hidden || receiver !== cec) {
            shrink.stop();
            compact = false;
        } else if (shown && now - lastStep < 450 && !compact) {
            shrink.play(shrinkTiming.duration);
            compact = true;
        }
        if (receiver !== cec) level = -1;
        confirmLevel(value, silenced);
        direction = delta < 0 ? -1 : 1;
        cec = receiver;
        lastStep = now;
        if (cec && pending !== false && !muted) sweep.restart();
        else { sweep.stop(); pulse = 1; }
        shown = true;
        if (opening) {
            slideStart = hidden ? barWidth + rightInset : slideOffset;
            slideEnd = 0;
            slide.play(entryTiming.duration);
        }
        expiry.restart();
    }
    function dismiss() {
        slideStart = slideOffset;
        slideEnd = barWidth + rightInset;
        // The narrow edge travels ~2, 9 and 22 design pixels in 33, 67 and 100 ms.
        slide.play(Math.round(Math.sqrt(Math.max(0, slideEnd - slideStart) / 0.0022)));
        shown = false;
    }
    MotionClock { id: slide }
    MotionClock { id: shrink }
    Timer { id: expiry; interval: 1400; onTriggered: hud.dismiss() }
    NumberAnimation { id: sweep; target: hud; property: "pulse"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }
    visible: drawing
    Accessible.role: Accessible.Indicator
    Accessible.name: Ui.text("Volume")

    Item {
        id: bar
        width: hud.barWidth; height: 192
        x: hud.width - width - hud.rightInset + hud.slideOffset
        anchors.verticalCenter: parent.verticalCenter

        ShaderEffect {
            id: material
            anchors.fill: parent
            property size px: Qt.size(width, height)
            readonly property real bleed: 12
            readonly property real spread: Styles.volume.blurScale
            readonly property vector3d tone: Styles.volume.tone
            readonly property real fillLift: Styles.volume.fillLift
            property variant source: backdrop
            property bool hasScene: !!hud.sceneSource
            property real fill: hud.muted ? 0 : Math.max(0, hud.level)
            Behavior on fill { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
            property real sweepY: hud.direction > 0 ? 1 - hud.pulse : hud.pulse
            property real pulseAlpha: Math.sin(Math.PI * hud.pulse)

            GlassSample {
                id: backdrop
                sceneSource: hud.drawing ? hud.sceneSource : null
                captureRect: Qt.rect(bar.x - material.bleed, bar.y - material.bleed,
                                     bar.width + 2 * material.bleed, bar.height + 2 * material.bleed)
                blurScale: material.spread
            }
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform highp vec2 px;
                uniform highp float bleed;
                uniform highp float spread;
                uniform highp float fill;
                uniform highp float sweepY;
                uniform highp float pulseAlpha;
                uniform mediump vec3 tone;
                uniform lowp float fillLift;
                uniform lowp float qt_Opacity;
                uniform bool hasScene;
                " + Lighting.shader + Lighting.panelTone + Blur.shader + "
                void main() {
                    highp vec2 p = qt_TexCoord0 * px;
                    highp vec2 delta = p - 0.5 * px;
                    highp float radius = 0.5 * px.x;
                    highp vec2 q = abs(delta) - 0.5 * px + radius;
                    highp float depth = -roundDistance(q, radius);
                    lowp float alpha = clamp(depth + 0.5, 0.0, 1.0) * qt_Opacity;
                    if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }
                    mediump vec3 body = vec3(0.18);
                    mediump vec3 reflection = vec3(0.0);
                    if (hasScene) {
                        highp vec2 n = glassNormal(q, sign(delta));
                        highp vec2 extent = px + 2.0 * bleed;
                        highp float bevel = min(radius, 8.0);
                        highp float bend = radius * (1.0 - smoothstep(1.3, bevel, depth));
                        highp vec2 uv = (p + bleed - n * bend) / extent;
                        mediump vec3 art = blurMenu(uv, vec2(0.0, spread / extent.y));
                        mediump vec3 incident = texture2D(source, (p + bleed) / extent).rgb;
                        mediump float shoulder = smoothstep(0.4, bevel, depth);
                        mediump vec3 transmitted = mix(art, incident, 0.12 + 0.32 * shoulder * (1.0 - shoulder));
                        body = transmitPanel(transmitted, tone);
                        highp float lip = 1.0 - smoothstep(0.25, 2.3, depth);
                        mediump float strength = 0.08 + 0.14 * max(n.x, 0.0);
                        reflection = lip * strength * (0.9 + 0.6 * incident) * (1.0 - body);
                        reflection += 0.18 * (4.0 * shoulder * (1.0 - shoulder)) * length(incident - art);
                    }
                    highp float amount = smoothstep(-0.5, 0.5, p.y - (1.0 - fill) * px.y);
                    mediump vec3 lit = body + amount * (vec3(fillLift) - 0.34 * body) + (1.0 - amount) * reflection;
                    highp float streak = exp(-38.0 * pow(abs(qt_TexCoord0.y - sweepY), 2.0)) * pulseAlpha;
                    lit += 0.34 * streak * (1.0 - clamp(lit, 0.0, 1.0));
                    gl_FragColor = vec4(clamp(lit, 0.0, 1.0) * alpha, alpha);
                }"
        }
        HomeSymbol {
            width: 24; height: 22
            anchors.centerIn: parent
            anchors.verticalCenterOffset: (parent.height - parent.width) / 2
            scale: parent.width / 62
            opacity: 1 - hud.narrow
            glyph: hud.muted ? "volume-muted" : "volume-speaker"
            ink: !hud.muted && hud.level > .18 ? "#393939" : "#fafafa"
        }
    }
}
