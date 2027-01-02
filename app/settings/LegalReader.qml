import QtQuick 2.9
import QtQuick.Window 2.2
import "../ui"
import "../design/motion"
import "../design/materials"
import "../design/materials/MaterialStyles.js" as Styles
import "../design/motion/Curves.js" as Curves
import "LegalText.js" as LegalText
import "../design/materials/Dither.js" as Dither

Item {
    id: reader
    AppearanceFade { id: appearance; light: reader.light; showing: reader.visible }
    property Item scene
    property string document: 'project'
    readonly property bool analytics: document === 'analytics'
    property bool light
    property bool opened: false
    signal finished()
    function finishExit() { if (!opened && !transition.running) finished(); }
    // tvOS 27.2 License, three 4K captures. Edge width is measured at
    // 10–90% on the Settings plate, in 1080p pixels. Exit has a longer tail.
    readonly property var defocus: Curves.fromPoints([[0,0],[35,.035],[75,.12],[110,.225],
        [145,.375],[175,.51],[210,.65],[245,.75],[280,.86],[320,.93],[380,.97],[500,1]])
    readonly property var refocus: Curves.fromPoints([[0,0],[65,.035],[100,.12],[133,.225],
        [167,.46],[200,.62],[250,.77],[300,.875],[350,.93],[400,.975],[450,.994],[500,1]])
    readonly property var darken: Curves.fromPoints([[0,0],[55,.04],[100,.14],[150,.34],
        [200,.51],[260,.66],[320,.82],[400,.94],[500,1]])
    readonly property var lighten: Curves.fromPoints([[0,0],[50,.035],[100,.18],[150,.47],
        [200,.67],[260,.84],[320,.92],[420,.98],[500,1]])
    // Both text blocks scale around the screen center, settling after the fade.
    readonly property var reveal: Curves.fromPoints([[0,0],[245,0],[265,.05],[300,.30],
        [330,.59],[360,.80],[400,.95],[445,1],[500,1]])
    readonly property var dismiss: Curves.fromPoints([[0,0],[17,.03],[50,.27],[83,.57],
        [117,.77],[150,.89],[200,.97],[250,1],[500,1]])
    readonly property var expand: Curves.fromPoints([[0,0],[245,0],[265,.06],[300,.18],
        [330,.38],[360,.58],[395,.75],[430,.86],[475,.94],[550,.985],[600,1]])
    readonly property var shrink: Curves.fromPoints([[0,0],[17,.04],[50,.30],[83,.57],
        [117,.77],[150,.89],[200,.97],[260,1]])
    readonly property real elapsed: transition.elapsed
    property bool entering: false
    property bool suppressHighlight: false
    property var initial: [0,0,0,0]
    function sample(start, forward, backward) {
        var curve = entering ? forward : backward;
        return start + ((entering ? 1 : 0) - start) * Curves.progressAt(curve, elapsed / curve.duration);
    }
    readonly property real blurAmount: sample(initial[0], darken, lighten)
    readonly property real footprint: 186 * sample(initial[1], defocus, refocus)
    readonly property real textInk: sample(initial[2], reveal, dismiss)
    readonly property real textScale: .9 + .1 * sample(initial[3], expand, shrink)
    readonly property real backdropLift: appearance.between(.103,.43)
    // Inverse response measured from the actual filter pyramid at spread .75.
    readonly property var filterCurve: Curves.timingForSamples(
        [0, 2, 4.5, 9.4, 20, 24, 28, 33, 51, 62, 72, 79, 85, 89, 92],
        [0, 0, 1, 2, 3, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9, 4].map(function(v) { return v / 4; }))
    onOpenedChanged: {
        if (opened) {
            slide.stop();
            startOffset = targetOffset = 0;
        }
        transition.stop();
        initial = [blurAmount, footprint / 186, textInk, (textScale - .9) * 10];
        entering = opened;
        transition.play(entering ? expand.duration : refocus.duration);
    }
    onElapsedChanged: if (elapsed >= 480) suppressHighlight = entering
    MotionClock {
        id: transition
        onFinished: if (!reader.opened) Qt.callLater(reader.finishExit)
    }
    // Both appearances use the same solid License and Privacy reader.
    readonly property color solidBackdrop: "#3f4446"
    readonly property color ink: light && !Accessibility.opaque ? '#151515' : 'white'
    // tvOS 27.2 License, measured on the 3840 × 2160 simulator at 2x.
    readonly property var timing: Curves.timingForSamples(
        [0, 17, 33, 50, 67, 83, 100, 133, 167, 200, 233, 267, 300, 350],
        [0, .034, .131, .257, .383, .499, .601, .751, .848, .906, .945, .970, .986, 1])
    property real targetOffset: 0
    property real startOffset: 0
    property real phase: 1
    readonly property real offset: startOffset + (targetOffset - startOffset) * Curves.progressAt(timing, phase)
    readonly property real maximum: Math.max(0, (licenses.active ? licenses.height : body.height) - 774)
    function advance(direction) {
        if (!opened) return;
        var next = Math.max(0, Math.min(maximum, targetOffset + direction * 412.5));
        if (next === targetOffset) return;
        var current = offset;
        slide.stop();
        startOffset = current;
        phase = 0;
        targetOffset = next;
        slide.start();
    }
    NumberAnimation {
        id: slide
        target: reader; property: 'phase'; from: 0; to: 1
        duration: reader.timing.duration
    }
    MaterialBlur {
        id: blur
        anchors.fill: parent
        visible: false
        scene: Accessibility.opaque ? null : reader.scene
        // Once the blur is opaque the live list is only needed as a texture.
        hideSource: reader.footprint >= 2
        material: reader.light ? Styles.lightEditor : Styles.darkEditor
        spread: .75 + Math.max(0, reader.footprint - 92) / 88
        // Grade after upsampling so the low-resolution texture retains its full tonal range.
        contrast: 1; lift: 0; chroma: 1
    }
    Rectangle {
        anchors.fill: parent
        visible: Accessibility.opaque
        color: reader.solidBackdrop
        opacity: reader.blurAmount
    }
    // Move through successively broader filter footprints instead of fading in a blurred still.
    ShaderEffect {
        anchors.fill: parent
        visible: !Accessibility.opaque
        property variant fine: blur.halfTexture
        property variant mid: blur.quarterTexture
        property variant soft: blur.eighthTexture
        property variant wide: blur.coarseTexture
        property variant finalPass: blur.texture
        property real amount: reader.blurAmount
        property real lift: reader.backdropLift
        property real level: 4 * Curves.progressAt(reader.filterCurve, reader.footprint / 92)
        opacity: Math.min(1, reader.footprint / 2)
        fragmentShader: Dither.shader + "\n
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D fine;
            uniform sampler2D mid;
            uniform sampler2D soft;
            uniform sampler2D wide;
            uniform sampler2D finalPass;
            uniform lowp float qt_Opacity;
            uniform highp float level;
            uniform highp float amount;
            uniform highp float lift;
            void main() {
                highp vec2 uv = qt_TexCoord0;
                highp vec4 c;
                if (level < 1.0) c = mix(texture2D(fine,uv), texture2D(mid,uv), level);
                else if (level < 2.0) c = mix(texture2D(mid,uv), texture2D(soft,uv), level-1.0);
                else if (level < 3.0) c = mix(texture2D(soft,uv), texture2D(wide,uv), level-2.0);
                else c = mix(texture2D(wide,uv), texture2D(finalPass,uv), level-3.0);
                highp float luma = dot(c.rgb, vec3(.2126,.7152,.0722));
                c.rgb = mix(c.rgb, vec3(.50*luma + lift*c.a) + .68*(c.rgb-luma), amount);
                gl_FragColor = ditherSdr(c * qt_Opacity);
            }"
    }
    Item {
        anchors.fill: parent
        opacity: reader.textInk
        scale: reader.textScale
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(135 - height / 2)
            text: reader.analytics ? Ui.text('About Analytics & Privacy') :
                  reader.document === 'license' ? Ui.text('License') : Ui.text('Project Information')
            color: reader.ink
            font: Style.face(57, Font.Medium)
        }
        Item {
            x: 413; y: 195; width: 1094; height: 825
            clip: true
            Loader {
                id: licenses
                active: reader.document === 'license'
                width: parent.width; y: body.y
                sourceComponent: LicenseBody { ink: reader.ink; offset: reader.offset }
            }
            UiText {
                id: body
                visible: !licenses.active
                y: 20 - Math.round(reader.offset * Screen.devicePixelRatio) / Screen.devicePixelRatio
                width: parent.width
                text: licenses.active ? "" : Ui.spaced(reader.analytics ? LegalText.analytics(Ui.language) : LegalText.content(Ui.language))
                textFormat: Text.PlainText
                color: reader.ink
                wrapMode: Text.Wrap
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(Style.noteSize * 1.24)
                font: Style.face(Style.noteSize, Font.Medium)
                antialiasing: true
            }
            // Keep glyphs on the main surface. Only the two edge strips sample the backdrop.
            Repeater {
                model: 2
                ShaderEffect {
                    width: parent.width; height: 78
                    y: index ? parent.height - height : 0
                    property variant background: Accessibility.opaque ? null : blur.texture
                    property color solid: Accessibility.opaque ? reader.solidBackdrop : "transparent"
                    property real lift: reader.backdropLift
                    property real amount: reader.blurAmount
                    property real edgeIndex: index
                    opacity: Math.min(1, (index ? reader.maximum - reader.offset : reader.offset) / height)
                    fragmentShader: Dither.shader + "\n
                        varying highp vec2 qt_TexCoord0;
                        uniform sampler2D background;
                        uniform lowp vec4 solid;
                        uniform lowp float qt_Opacity;
                        uniform highp float edgeIndex;
                        uniform highp float amount;
                        uniform highp float lift;
                        void main() {
                            highp vec2 p = qt_TexCoord0;
                            if (solid.a > .5) {
                                gl_FragColor = solid * (qt_Opacity * mix(1.0-p.y,p.y,edgeIndex));
                                return;
                            }
                            highp vec2 uv = (vec2(413.0,195.0+747.0*edgeIndex)+p*vec2(1094.0,78.0))/vec2(1920.0,1080.0);
                            highp vec4 c = texture2D(background, uv);
                            highp float luma = dot(c.rgb, vec3(.2126,.7152,.0722));
                            c.rgb = mix(c.rgb, vec3(.50*luma + lift*c.a) + .68*(c.rgb-luma), amount);
                            gl_FragColor = ditherSdr(c * (qt_Opacity * mix(1.0-p.y,p.y,edgeIndex)));
                        }"
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: if (mouse.button === Qt.RightButton) reader.opened = false
        onWheel: if (wheel.angleDelta.y) reader.advance(wheel.angleDelta.y < 0 ? 1 : -1)
    }
}
