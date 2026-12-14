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
    property string outputGlyph: "tv-speakers"
    property real level: -1
    property bool cec: false
    property bool muted: false
    property int direction: 1
    property bool shown: false
    // volume-cec.gif, 50 ms/frame. Up: frames 72–80, down: 184–192.
    // Half-brightness crossings along the bar, measured from the starting cap.
    // The front runs off the far end while the trailing edge catches up.
    readonly property var sweepTail: Curves.fromPoints([
        [0,0],[94,0],[155,.31],[205,.59],[252,.77],[296,.885],[340,.948],[380,.982],[425,1]
    ])
    readonly property var sweepFade: Curves.fromPoints([
        [0,0],[32,.81],[94,.96],[155,1],[205,.94],[252,.81],[296,.62],[340,.36],[380,.16],[425,0]
    ])
    readonly property real sweepTime: sweep.elapsed / sweepTail.duration
    property real pendingShade: 0
    property bool compact: false
    readonly property real narrow: compact ? Curves.progressAt(shrinkTiming, shrink.elapsed / shrinkTiming.duration) : 0
    property real slideStart: 74
    property real slideEnd: 74
    readonly property real slideTime: slide.duration > 0 ? slide.elapsed / slide.duration : 1
    readonly property real slideProgress: slideEnd === 0 ? Curves.progressAt(entryTiming, slideTime) : slideTime * slideTime
    readonly property real slideOffset: slideStart + (slideEnd - slideStart) * slideProgress
    property real scaleStart: .96
    readonly property real sizeProgress: slideEnd===0 ? 1-Math.pow(1-slideTime,2.4) : slideTime*slideTime
    readonly property real barScale: scaleStart + ((slideEnd===0 ? 1 : .96)-scaleStart)*sizeProgress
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
        if (muted) clearReceiver();
    }
    function clearReceiver() {
        sweep.stop(); settle.stop(); shade.stop(); pendingShade = 0;
    }
    function step(value, delta, receiver, silenced, pending) {
        var hidden = !drawing;
        var opening = !shown;
        if (hidden) {
            shrink.stop();
            compact = false;
            clearReceiver();
        } else if (!compact) {
            shrink.play(shrinkTiming.duration);
            compact = true;
        }
        if (receiver !== cec) level = -1;
        confirmLevel(value, silenced);
        direction = delta < 0 ? -1 : 1;
        cec = receiver;
        if (!hidden && cec && pending !== false && !muted) {
            if (pendingShade < 1 && (!shade.running || shade.to !== 1)) {
                shade.to = 1; shade.duration = 85; shade.restart();
            }
            sweep.play(sweepTail.duration);
            settle.restart();
        } else if (!cec || muted) clearReceiver();
        shown = true;
        if (opening) {
            scaleStart = hidden ? .96 : barScale;
            slideStart = hidden ? barWidth + rightInset : slideOffset;
            slideEnd = 0;
            slide.play(entryTiming.duration);
        }
        expiry.restart();
    }
    function dismiss() {
        scaleStart = barScale;
        slideStart = slideOffset;
        slideEnd = barWidth + rightInset;
        // The narrow edge travels ~2, 9 and 22 design pixels in 33, 67 and 100 ms.
        slide.play(Math.round(Math.sqrt(Math.max(0, slideEnd - slideStart) / 0.0022)));
        shown = false;
    }
    MotionClock { id: slide }
    MotionClock { id: shrink }
    Timer { id: expiry; interval: 1400; onTriggered: hud.dismiss() }
    MotionClock { id: sweep }
    // Frames 276–285: restore the confirmed fill once per burst, not per reply.
    Timer {
        id: settle; interval: 600
        onTriggered: { shade.to = 0; shade.duration = 350; shade.restart(); }
    }
    NumberAnimation { id: shade; target: hud; property: "pendingShade"; easing.type: Easing.InOutSine }
    visible: drawing
    Accessible.role: Accessible.Indicator
    Accessible.name: Ui.text("Volume")

    Item {
        id: bar
        width: hud.barWidth * hud.barScale; height: 192 * hud.barScale
        x: hud.width - width - hud.rightInset + hud.slideOffset
        anchors.verticalCenter: parent.verticalCenter

        Shadow {
            shapeW: bar.width; shapeH: bar.height; radius: bar.width/2
            blur: 16; dy: 3; strength: .16
        }
        ShaderEffect {
            id: material
            anchors.fill: parent
            property size px: Qt.size(width, height)
            readonly property real bleed: 10
            readonly property real rim: Styles.volume.rim
            readonly property real spread: Styles.volume.blurScale
            readonly property vector3d tone: Styles.volume.tone
            readonly property real fillLift: Styles.volume.fillLift
            property variant source: backdrop
            property bool hasScene: !!hud.sceneSource
            property real fill: hud.muted ? 0 : Math.max(0, hud.level)
            Behavior on fill {
                enabled: hud.drawing && (!hud.cec || hud.compact)
                NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
            }
            property real front: 1.36 * (1 - Math.pow(1-Math.min(1,sweep.elapsed/266),2.15))
            property real tail: Curves.progressAt(hud.sweepTail,hud.sweepTime)
            property real direction: hud.direction
            property real pulseAlpha: sweep.running ? Curves.progressAt(hud.sweepFade, hud.sweepTime) : 0
            property real shadeAmount: hud.pendingShade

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
                uniform lowp float rim;
                uniform highp float fill;
                uniform highp float front;
                uniform highp float tail;
                uniform highp float direction;
                uniform highp float pulseAlpha;
                uniform highp float shadeAmount;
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
                    mediump vec3 body = vec3(0.15);
                    mediump vec3 art = body;
                    highp vec2 n = glassNormal(q, sign(delta));
                    if (hasScene) {
                        highp vec2 extent = px + 2.0 * bleed;
                        highp float bevel = min(radius, 9.0);
                        highp float bend = glassBend(depth, bevel, min(radius*.52,12.0));
                        highp vec2 uv = (p + bleed - n * bend) / extent;
                        art = blurMenu(uv, vec2(0.0, spread / extent.y));
                        body = transmitPanel(art, tone);
                    }
                    highp float amount = smoothstep(-0.5, 0.5, p.y - (1.0 - fill) * px.y);
                    // Retain separation on white artwork without flattening dark scenes.
                    mediump float light = smoothstep(.35,.95,panelLuma(art));
                    mediump vec3 track = glassRim(body*(1.0-.18*light),art,n,depth,1.45,rim);
                    mediump vec3 filled = vec3(fillLift) + .25*body + .08*light;
                    filled += .055*rimCoverage(depth,1.0)*(1.0-filled);
                    filled = mix(filled, track, .55*shadeAmount);
                    mediump vec3 lit = mix(track,filled,amount);
                    highp float y = direction > 0.0 ? 1.0-qt_TexCoord0.y : qt_TexCoord0.y;
                    highp float soft = mix(.038, direction > 0.0 ? .50 : .26, 1.0-tail);
                    highp float trail = smoothstep(tail-soft,tail+soft,y);
                    highp float lead = 1.0-smoothstep(front-.24,front+.24,y);
                    highp float streak = mix(1.0,trail,smoothstep(.0,.24,tail))*lead*pulseAlpha;
                    lit += 0.50 * streak * (1.0 - clamp(lit, 0.0, 1.0));
                    gl_FragColor = vec4(clamp(lit, 0.0, 1.0) * alpha, alpha);
                }"
        }
        HomeSymbol {
            width: 24; height: 22
            anchors.centerIn: parent
            anchors.verticalCenterOffset: (parent.height - parent.width) / 2
            scale: parent.width / 62
            opacity: 1 - hud.narrow
            glyph: hud.muted ? "volume-muted" : hud.outputGlyph
            ink: !hud.muted && hud.level > .18 ? "#484848" : "#fafafa"
        }
    }
}
