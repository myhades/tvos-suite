import QtQuick 2.9
import "../ui"
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/GlassLighting.js" as Lighting
import "../design/materials/MenuBlur.js" as Blur
import "../design/materials/Dither.js" as Dither
import "../design/motion/Curves.js" as Curves
import "../design/motion"
import "../design/materials"

Item {
    id: hud
    readonly property alias barMaterial: material
    property Item sceneSource
    property Item overlaySource
    property string outputGlyph: "tv-speakers"
    property real level: -1
    property bool cec: false
    property bool muted: false
    property int direction: 1
    property bool shown: false
    // volume-cec.gif, 50 ms samples, frames 72–80 and 185–193.
    // Distances are measured from the starting cap, normalized to the track.
    // The front crosses most of the track before the trailing edge accelerates.
    readonly property var sweepFront: Curves.fromPoints([
        [0,0],[25,.27],[75,.91],[125,1.21],[175,1.37],[425,1.4]
    ])
    readonly property var sweepTail: Curves.fromPoints([
        [0,0],[25,0],[75,.19],[125,.45],[175,.686],[225,.817],
        [275,.914],[325,.958],[375,.99],[425,1]
    ])
    readonly property var sweepFade: Curves.fromPoints([
        [0,0],[25,.39],[75,.50],[125,.54],[175,.47],[225,.41],
        [275,.29],[325,.22],[375,.085],[425,0]
    ])
    readonly property real sweepTime: sweep.elapsed / sweepTail.duration
    property real pendingShade: 0
    property bool compact: false
    property real widthStart: 0
    readonly property real narrow: shrink.running
        ? widthStart + ((compact ? 1 : 0) - widthStart) * Curves.progressAt(shrinkTiming, shrink.elapsed / shrinkTiming.duration)
        : compact ? 1 : 0
    property real slideStart: expandedWidth + rightInset
    property real slideEnd: expandedWidth + rightInset
    readonly property real slideTime: slide.duration > 0 ? slide.elapsed / slide.duration : 1
    readonly property real slideProgress: slideEnd === 0 ? Curves.progressAt(entryTiming, slideTime)
                                         : compact ? Curves.progressAt(exitTiming, slideTime) : slideTime * slideTime
    readonly property real slideOffset: slideStart + (slideEnd - slideStart) * slideProgress
    property real scaleStart: .96
    readonly property real sizeProgress: slideEnd===0 ? 1-Math.pow(1-slideTime,2.4) : slideTime*slideTime
    readonly property real barScale: scaleStart + ((slideEnd===0 || compact ? 1 : .96)-scaleStart)*sizeProgress
    readonly property bool drawing: shown || slide.running
    // Retail 27.3.1, take 12. Normalize travel to the HUD plus its gutter.
    readonly property var entryTiming: Curves.fromPoints([
        [0,0], [33,.108], [67,.235], [100,.403], [133,.538],
        [167,.657], [200,.75], [233,.815], [267,.871],
        [300,.915], [333,.94], [367,.958], [400,.976], [467,.992], [500,1]
    ])
    readonly property var exitTiming: Curves.fromPoints([
        [0,0],[33,.07],[50,.16],[83,.41],[116,.69],[150,.94],[167,1]
    ])
    // Take 10. Only the pressed end stretches (18–19 of 460 px).
    readonly property var limitTiming: Curves.fromPoints([
        [0,0],[33,.48],[67,.88],[90,1],[117,.98],[167,.70],
        [217,.43],[267,.25],[333,.12],[400,.04],[500,0]
    ])
    MotionClock {
        id: limit
        property int end: 0
        property real initial: 0
        readonly property real amount: running ? Curves.progressAt(hud.limitTiming, elapsed / duration) : 0
        readonly property real stretch: running && elapsed < 90 ? initial + (1-initial)*amount : amount
    }
    readonly property var shrinkTiming: Curves.fromPoints([
        [0,0], [33,0.155], [67,0.343], [100,0.508], [133,0.641], [167,0.751],
        [200,0.829], [233,0.884], [267,0.917], [300,0.950], [367,0.983], [500,1]
    ])
    // The five-column reference has a 58 px gutter. Match its overlap
    // on our 90 px gutter without tying the HUD to the current app or focus.
    readonly property real expandedWidth: 102
    readonly property real expandedHeight: 312
    readonly property real compactWidth: 17
    readonly property real barWidth: expandedWidth + (compactWidth - expandedWidth) * narrow
                                     - compactWidth * .1 * limit.stretch
    readonly property real rightInset: 22

    readonly property real displayedLevel: fillMotion.value
    // The reference moves ~21 px on a 340 px track. On a 1–2% step
    // a rest-start spring spends the first frames below one visible pixel.
    // Give small steps an initial slope, retaining the measured large-step tail.
    MotionClock {
        id: fillMotion
        property real value: 0
        property real velocity: 0
        property real target: 0
        property real offset: 0
        property real coefficient: 0
        property real rate: 0
        function retarget(next, immediate) {
            if (immediate) {
                stop()
                target = value = next
                velocity = 0
                return
            }
            if (target === next) return
            target = next
            offset = value - next
            var distance = Math.abs(offset)
            var small = Math.max(0, Math.min(1, (.0625 - distance) / .0425))
            rate = (offset < 0 ? 17.64 : 15.7) + 4 * small
            var direction = offset < 0 ? 1 : -1
            var limit = distance * rate
            // Preserve a faster repeat, discard opposing momentum and keep
            // the critically damped response monotonic in either direction.
            var launch = limit * .58 * small
            velocity = direction * Math.min(limit, Math.max(launch, direction * velocity))
            coefficient = velocity + rate * offset
            play(500)
        }
        onElapsedChanged: {
            var seconds = elapsed / 1000
            var decay = Math.exp(-rate * seconds)
            var remaining = (offset + coefficient * seconds) * decay
            value = target + remaining
            velocity = coefficient * decay - rate * remaining
        }
        onFinished: { value = target; velocity = 0 }
    }
    // A receiver may acknowledge a relative command without reporting a level.
    function confirmLevel(value, silenced) {
        if (limit.running && (silenced || value !== (limit.end > 0 ? 1 : 0))) limit.stop()
        var unknown = level < 0
        if (isFinite(value) && value >= 0) level = Math.min(1, value)
        muted = silenced
        if (muted) clearReceiver()
        fillMotion.retarget(muted ? 0 : Math.max(0,level), !drawing || unknown)
    }
    function clearReceiver() {
        sweep.stop(); settle.stop(); shade.stop(); pendingShade = 0;
    }
    function step(value, delta, receiver, silenced, pending) {
        var hidden = !drawing;
        var opening = !shown;
        // A key at an already confirmed limit, never an unsolicited report
        // or a pending CEC command. Keep repeated presses continuous.
        var push = !opening && !pending && !muted && !silenced && receiver === cec
                   && value === level && ((delta > 0 && value === 1) || (delta < 0 && value === 0));
        if (push) {
            limit.initial = limit.stretch;
            limit.end = delta > 0 ? 1 : -1;
            limit.play(limitTiming.duration);
        } else limit.stop();
        if (hidden) {
            shrink.stop();
            compact = false;
            clearReceiver();
        } else if (compact !== (delta !== 0)) {
            // Mute and unmute always reveal the output glyph, even mid-contraction.
            widthStart = narrow;
            compact = delta !== 0;
            shrink.play(shrinkTiming.duration);
        }
        if (receiver !== cec) level = -1;
        if (hidden && delta === 0 && value >= 0) {
            // Start a fresh mute gesture at the previous audible level (or silence).
            // A reversal while visible already has a live fill position.
            level = value;
            muted = silenced;
            fillMotion.retarget(silenced ? value : 0, true);
            fillMotion.retarget(silenced ? 0 : value, false);
        } else confirmLevel(value, silenced);
        if (delta !== 0) direction = delta < 0 ? -1 : 1;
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
        // The narrow edge travels ~4, 16 and 37 design pixels in 33, 67 and 100 ms.
        slide.play(compact ? exitTiming.duration : Math.round(Math.sqrt(Math.max(0, slideEnd - slideStart) / 0.00365)));
        shown = false;
    }
    MotionClock { id: slide }
    MotionClock { id: shrink }
    Timer { id: expiry; interval: 2000; onTriggered: hud.dismiss() }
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
        readonly property real extra: hud.expandedHeight * .04 * limit.stretch
        width: hud.barWidth * hud.barScale; height: hud.expandedHeight * hud.barScale + extra
        x: hud.width - width - hud.rightInset + hud.slideOffset
        y: (hud.height - height - limit.end * extra) / 2

        ShaderEffect {
            id: material
            anchors.fill: parent
            property size px: Qt.size(width, height)
            // Keep the crop stationary through entry and compacting. A
            // changing texture allocation also shifts the subpixel sample grid.
            readonly property int blurRadius: 26
            readonly property real bleed: Math.ceil(hud.expandedHeight * .04) + blurRadius
            readonly property size extent: Qt.size(hud.expandedWidth + hud.rightInset + bleed,
                                                   hud.expandedHeight + 2 * bleed)
            readonly property vector2d origin: Qt.vector2d(bar.x - backdrop.captureRect.x,
                                                          bar.y - backdrop.captureRect.y)
            readonly property real rim: Styles.volume.rim
            readonly property real refraction: Styles.volume.refraction
            readonly property real bevel: Styles.volume.bevel
            // Contiguous bilinear pairs. Spacing out the old 14 px kernel
            // aliases fine detail, especially at the refracted edge.
            readonly property string blurKernel: Blur.buildKernel(blurRadius, Styles.volume.blurSigma)
            readonly property vector3d tone: Styles.volume.tone
            readonly property real trackLift: Styles.volume.trackLift
            readonly property real fillLift: Styles.volume.fillLift
            property variant source: filtered
            property variant glyphMask: symbolTexture
            property bool mutedGlyph: hud.muted
            property real glyphAspect: symbol.width / symbol.height
            property bool hasScene: !!hud.sceneSource || !!hud.overlaySource
            property real fill: hud.displayedLevel
            property real narrow: hud.narrow
            property real front: Curves.progressAt(hud.sweepFront,hud.sweepTime)
            property real tail: Curves.progressAt(hud.sweepTail,hud.sweepTime)
            property real direction: hud.direction
            property real pulseAlpha: sweep.running ? Curves.progressAt(hud.sweepFade, hud.sweepTime) : 0
            property real shadeAmount: hud.pendingShade

            // Capture only the volume strip. Keep the HUD itself out of both source trees.
            Item {
                id: combined
                visible: false
                width: hud.width; height: hud.height
                readonly property bool sampling: hud.drawing && !!hud.overlaySource
                ShaderEffectSource {
                    sourceItem: combined.sampling ? hud.sceneSource : null
                    sourceRect: backdrop.captureRect
                    x: sourceRect.x; y: sourceRect.y; width: sourceRect.width; height: sourceRect.height
                }
                ShaderEffectSource {
                    sourceItem: combined.sampling ? hud.overlaySource : null
                    sourceRect: backdrop.captureRect
                    x: sourceRect.x; y: sourceRect.y; width: sourceRect.width; height: sourceRect.height
                }
            }
            GlassSample {
                id: backdrop
                sceneSource: !hud.drawing ? null : combined.sampling ? combined : hud.sceneSource
                fullWidth: true
                captureRect: Qt.rect(hud.width - material.extent.width, (hud.height-material.extent.height)/2,
                                     material.extent.width, material.extent.height)
                kernel: material.blurKernel
            }
            // Complete the vertical filter before refraction. This keeps the
            // rim, highlight and reflection on the same antialiased texture.
            ShaderEffectSource {
                id: filtered
                visible: false; smooth: true
                textureSize: material.extent
                sourceItem: hud.drawing && hud.sceneSource ? vertical : null
            }
            ShaderEffect {
                id: vertical
                visible: false
                width: material.extent.width; height: material.extent.height
                property variant source: backdrop
                property real texel: 1 / height
                fragmentShader: "varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform highp float texel;
                    uniform lowp float qt_Opacity;
                    " + material.blurKernel + "
                    void main() {
                        gl_FragColor = vec4(blurMenu(qt_TexCoord0, vec2(0.,texel)), 1.) * qt_Opacity;
                    }"
            }
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform sampler2D glyphMask;
                uniform bool mutedGlyph;
                uniform highp float glyphAspect;
                uniform highp vec2 px;
                uniform highp vec2 extent;
                uniform highp vec2 origin;
                uniform lowp float rim;
                uniform mediump float refraction;
                uniform mediump float bevel;
                uniform highp float fill;
                uniform highp float narrow;
                uniform highp float front;
                uniform highp float tail;
                uniform highp float direction;
                uniform highp float pulseAlpha;
                uniform highp float shadeAmount;
                uniform mediump vec3 tone;
                uniform mediump float trackLift;
                uniform lowp float fillLift;
                uniform lowp float qt_Opacity;
                uniform bool hasScene;
                " + Lighting.shader + Lighting.panelTone + Dither.shader + "
                void main() {
                    highp vec2 p = qt_TexCoord0 * px;
                    highp vec2 delta = p - 0.5 * px;
                    highp float radius = 0.5 * px.x;
                    highp vec2 q = abs(delta) - 0.5 * px + radius;
                    // Ease the broad cap into the straight sides without a hard tangent.
                    highp float shoulderSpan = radius * .85;
                    highp float blend = max(0., shoulderSpan - abs(q.y));
                    q.y = max(q.y,0.) + .25*blend*blend/shoulderSpan;
                    highp float depth = -roundDistance(q, radius);
                    lowp float alpha = clamp(depth + 0.5, 0.0, 1.0) * qt_Opacity;
                    if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }
                    mediump vec3 body = vec3(0.15);
                    mediump vec3 art = body;
                    highp vec2 n = glassNormal(q, sign(delta));
                    // The lens folds the background over the inside of the lip.
                    // Derive the lens and reflection from the changing capsule radius.
                    highp float t = clamp(depth / (radius * bevel), 0.0, 1.0);
                    highp float bend = radius * min(1.13, refraction * (1.0-t)*(1.0-t)*(1.0-.33*t));
                    highp vec2 uv = (p + origin - n * bend) / extent;
                    highp float unit = clamp(radius / 39.0, .8, 1.4);
                    highp float d = depth / unit;
                    mediump vec3 reflection = vec3(0.);
                    mediump vec3 edgeArt = vec3(0.);
                    mediump float glint = 0.;
                    mediump float chroma = 0.;
                    if (hasScene) {
                        art = texture2D(source,uv).rgb;
                        // At the steepest part of the fold a screen pixel spans
                        // several background pixels. Integrate along its normal.
                        if (t < .65) {
                            highp vec2 offset = n * (1.-t) * (1.45-1.6*t) / extent;
                            art = .5*art + .25*(texture2D(source,uv-offset).rgb + texture2D(source,uv+offset).rgb);
                        }
                        chroma = max(max(art.r,art.g),art.b) - min(min(art.r,art.g),art.b);
                        body = transmitPanel(art, tone) + (.09 + .31*panelLuma(art)) * chroma;
                        if (t < 1.0) {
                            mediump vec3 outer = texture2D(source,uv + n * 5.0 * unit / extent).rgb;
                            mediump vec3 inner = texture2D(source,uv - n * 5.0 * unit / extent).rgb;
                            glint = max(0.,panelLuma(outer-inner)) * (1.-smoothstep(.35,.8,t));
                            edgeArt = texture2D(source,(p+origin)/extent).rgb;
                            reflection = texture2D(source,(p + origin - n*radius*1.6)/extent).rgb;
                        }
                    }
                    mediump float light = smoothstep(.35,.95,panelLuma(art));
                    // Preserve dark tracks and let brighter artwork through both widths.
                    mediump vec3 emptyTrack = body*(1.0-.09*light);
                    // Lift neutral highlights without washing out saturated artwork or the fill.
                    emptyTrack += trackLift * smoothstep(.20,.80,panelLuma(art)) * (1.-chroma);
                    emptyTrack = mix(emptyTrack, vec3(1.), .044*chroma);
                    // The dark blue Retail backdrop transmits through both halves.
                    // Bound the lift on saturated covers and leave neutrals alone.
                    mediump float tint = min(chroma,.10);
                    mediump float dark = 1.-smoothstep(.20,.55,panelLuma(art));
                    mediump vec3 hue = (art-panelLuma(art)) * (tint/max(chroma,.001));
                    emptyTrack += .26*tint*dark;
                    // Bright tinted glass preserves the backdrop hue without
                    // the white lift used for neutral highlights.
                    mediump float pastel = smoothstep(.55,.78,panelLuma(art))*smoothstep(.02,.15,chroma);
                    emptyTrack += pastel*(.22*hue-.047);
                    mediump vec3 track = emptyTrack;
                    track += (1.0-track)*glint*.57;
                    // Soft top arc, a stronger vertical reflection on the right,
                    // and a dark shoulder where bright artwork crosses the left lip.
                    highp float side = max(n.x,0.)*max(n.x,0.);
                    highp float crown = max(-n.y,0.);
                    highp float top = pow(crown,8.0);
                    highp float lip = exp(-1.25*(d-1.05)*(d-1.05));
                    highp float shoulder = 1.-smoothstep(.0,4.0,d);
                    // Peak at the right tangent, then fall back to a quieter rail.
                    highp float tangent = (p.y-radius)/radius;
                    highp float hotspot = exp(-8.0*tangent*tangent);
                    mediump float strength = .15*top + side*side*side*(.29+.405*hotspot-.02*qt_TexCoord0.y)*(1.-smoothstep(.0,.08,tint));
                    track += rim*(.8*lip+.2*shoulder)*strength*(1.-track);
                    track += .055*side*side*lip*(reflection-panelLuma(reflection));
                    track += (1.-side)*shoulder*(edgeArt-panelLuma(edgeArt))*.42;
                    track += (1.-side)*(.20*lip+.31*max(0.,1.-d))*edgeArt*(1.-pastel);
                    // Once narrow, the empty track has no lit vertical rail.
                    // A soft reflection follows the cap, strongest just left of centre.
                    highp float slim = smoothstep(.40,1.0,narrow);
                    highp float arc = max(0.,dot(n,vec2(-.32,-.9474)));
                    highp float cap = exp(-.72*(depth-1.6)*(depth-1.6))*arc*arc*arc;
                    mediump vec3 slimTrack = emptyTrack;
                    slimTrack += (1.-slimTrack)*(.10*cap + .004*lip);
                    track = mix(track,slimTrack,slim);
                    highp float amount = smoothstep(-0.5, 0.5, p.y - (1.0 - fill) * px.y);
                    mediump vec3 filled = vec3(fillLift) + .25*clamp(body,0.,1.) + .18*smoothstep(.15,.66,panelLuma(art));
                    // Colored light still transmits through the pale fill at the waterline.
                    filled += .12*max(art-panelLuma(art)*.55, vec3(0.))*smoothstep(.15,.55,length(art-panelLuma(art)));
                    filled += (.87*tint + 1.05*hue) * (1.-smoothstep(.10,.40,chroma));
                    // Allow highlight headroom under the translucent glyph.
                    filled = mix(filled,vec3(1.16),smoothstep(.60,.78,panelLuma(art)));
                    // Quiet side rails over a uniform dark background, retaining
                    // the folded highlight wherever artwork crosses the lens.
                    mediump float quiet = abs(n.x) * (1.-smoothstep(.01,.12,length(edgeArt-art)))
                                          * (1.-smoothstep(.12,.32,panelLuma(art)));
                    track = mix(track, emptyTrack, quiet);
                    highp float rails = exp(-.62*(depth-1.25)*(depth-1.25))*abs(n.x);
                    filled += mix(.18*lip*side, (.145+.017*n.x)*rails, slim)*(1.0-filled)*(1.-quiet);
                    filled += .085*exp(-1.4*(depth-2.25)*(depth-2.25))*(.4+.6*side)*(1.-quiet);
                    filled = mix(filled, track, .55*shadeAmount);
                    mediump vec3 lit = mix(track,filled,amount);
                    highp float y = direction > 0.0 ? 1.0-qt_TexCoord0.y : qt_TexCoord0.y;
                    if (pulseAlpha > 0.) {
                        // A broad light gradient contracts into the destination
                        // cap. The leading edge has already passed it by then.
                        highp float soft = mix(.064,.49,1.-tail);
                        highp float trail = smoothstep(tail-soft,tail+soft,y);
                        highp float lead = 1.-smoothstep(front-.24,front+.24,y);
                        highp float streak = mix(1.,trail,smoothstep(.0,.16,tail))*lead;
                        // Boost only the crest, preserving the soft ends and fade-out.
                        highp float glow = pulseAlpha * streak;
                        glow += .17 * smoothstep(.18,.54,glow);
                        lit += glow * (1.-clamp(lit,0.,1.));
                    }
                    // Outline the entire capsule after compositing the track, fill and CEC pulse.
                    highp float seam = exp(-1.55*(depth-.76)*(depth-.76));
                    highp float roll = 1.-smoothstep(.0, min(radius*.65,6.), depth);
                    lit *= 1.-(.115*seam+.055*roll)*(1.-quiet)*(1.-light);
                    // Directional reflections on the caps, not vertical white rails.
                    highp float capLight = max(0.,dot(n,vec2(-.12,-.993)));
                    highp float footLight = max(n.y,0.);
                    mediump vec3 reflected = max(vec3(0.), 1.8*tint + 2.9*hue)*dark;
                    highp float capWeight = capLight*capLight*capLight*capLight;
                    lit += (reflected + .32*tint + .18*smoothstep(.20,.55,panelLuma(art))) * max(0.,1.12-.43*d)
                           * capWeight * (1.-amount);
                    lit += (reflected*.40 + .11*seam + .045*roll)
                           * (1.-smoothstep(.6,2.1,d)) * footLight*footLight * amount;
                    // Retail, 10–20% AirPlay output. The same dark symbol covers
                    // both halves. Composite before clipping the bright fill.
                    highp vec2 iconUV = (p - vec2(radius, px.y-radius*.99))
                        / (px.x * (27./78.) * vec2(glyphAspect,1.)) + .5;
                    if (narrow < 1. && all(lessThan(abs(iconUV-.5),vec2(.5)))) {
                        mediump float mask = texture2D(glyphMask,iconUV,-.8).a * (1.-narrow);
                        if (mutedGlyph)
                            lit = mix(lit, vec3(1.-smoothstep(.42,.62,panelLuma(lit))), .82*mask);
                        else lit *= 1.-.65*mask;
                    }
                    gl_FragColor = ditherSdr(vec4(clamp(lit, 0.0, 1.0) * alpha, alpha));
                }"
        }
        ShaderEffectSource {
            id: symbolTexture
            visible: false
            smooth: true
            mipmap: true
            textureSize: Qt.size(symbol.width * 3, symbol.height * 3)
            sourceItem: hud.drawing && hud.narrow < 1 ? symbol : null
        }
        SymbolIcon {
            id: symbol
            visible: false
            // The speaker occupies 20 x 27. Use the same optical height
            // for the TV + speaker and cap the wider Bluetooth silhouette.
            width: glyph === "bluetooth-speaker" ? 40 : 36
            height: 27
            weight: "semibold"
            mipBias: glyph === "speaker" ? -.65 : -.45
            readonly property bool combo: !hud.muted && (hud.outputGlyph==="tvPod" || hud.outputGlyph==="tvMini")
            glyph: hud.muted ? "volume-muted" : combo ? "" : hud.outputGlyph
            Loader {
                anchors.fill: parent
                active: parent.combo
                property color tint: parent.ink
                sourceComponent: StackedOutputIcon {
                    mini: hud.outputGlyph === "tvMini"
                    ink: parent.tint
                }
            }
            ink: "white"
        }
    }
}
