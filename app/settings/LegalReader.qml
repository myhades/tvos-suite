import QtQuick 2.9
import QtQuick.Window 2.2
import "../ui"
import "../design/materials"
import "../design/materials/MaterialStyles.js" as Styles
import "../design/motion/Curves.js" as Curves
import "LegalText.js" as LegalText
import "../design/materials/Dither.js" as Dither

Item {
    id: reader
    property Item scene
    property bool light
    property bool opened: false
    signal finished()
    function finishExit() { if (!opened && !transition.running) finished(); }
    // Left edge of the Settings plate, 10–90% width in 1080p pixels.
    // Time the filtering separately from contrast. The edge spreads first,
    // then the broad silhouette settles behind the text.
    readonly property var focusCurve: Curves.timingForSamples(
        [0, 20, 35, 60, 75, 100, 120, 140, 155, 175, 205, 235, 300, 360, 440],
        [0, 4, 7, 17, 23, 35, 54, 70, 87, 112, 149, 158, 163, 165, 166].map(function(w) { return w / 166; }))
    readonly property var toneCurve: Curves.timingForSamples(
        [0, 30, 75, 120, 170, 210, 240, 290, 360, 440],
        [0, .20, .29, .38, .48, .57, .70, .83, .94, 1])
    readonly property var spreadCurve: Curves.timingForSamples(
        [0, 10, 26, 41, 52, 63, 74],
        [0, .10, .25, .40, .55, .70, .85].map(function(v) { return v / .85; }))
    property real blurPhase: 0
    readonly property real blurAmount: Curves.progressAt(toneCurve, blurPhase)
    readonly property real footprint: 166 * Curves.progressAt(focusCurve, blurPhase)
    // Inverse response measured from the actual filter pyramid at spread .75.
    readonly property var filterCurve: Curves.timingForSamples(
        [0, 2, 4.5, 9.4, 20, 24, 28, 33, 51, 62, 72, 79, 85, 89, 92],
        [0, 0, 1, 2, 3, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9, 4].map(function(v) { return v / 4; }))
    property real textInk: 0
    onOpenedChanged: {
        transition.stop();
        blurTime.from = blurPhase;
        textTime.from = textInk;
        blurTime.to = textTime.to = opened ? 1 : 0;
        blurTime.duration = opened ? focusCurve.duration : 540;
        delay.duration = opened ? 164 : 0;
        textTime.duration = opened ? 220 : 175;
        transition.start();
    }
    ParallelAnimation {
        id: transition
        NumberAnimation {
            id: blurTime
            target: reader; property: 'blurPhase'
        }
        SequentialAnimation {
            PauseAnimation { id: delay }
            NumberAnimation {
                id: textTime
                target: reader; property: 'textInk'
                easing.type: Easing.InOutSine
            }
        }
        onRunningChanged: if (!running && !reader.opened && reader.blurAmount === 0) Qt.callLater(reader.finishExit)
    }
    readonly property color ink: light ? '#151515' : 'white'
    // tvOS 27.2 License, measured on the 3840 × 2160 simulator at 2x.
    readonly property var timing: Curves.timingForSamples(
        [0, 17, 33, 50, 67, 83, 100, 133, 167, 200, 233, 267, 300, 350],
        [0, .034, .131, .257, .383, .499, .601, .751, .848, .906, .945, .970, .986, 1])
    property real targetOffset: 0
    property real startOffset: 0
    property real phase: 1
    readonly property real offset: startOffset + (targetOffset - startOffset) * Curves.progressAt(timing, phase)
    readonly property real maximum: Math.max(0, body.height - 774)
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
        scene: reader.scene
        material: reader.light ? Styles.lightEditor : Styles.darkEditor
        spread: .75 + .85 * Curves.progressAt(reader.spreadCurve, (reader.footprint - 92) / 74)
        // Grade after upsampling so the low-resolution texture retains its full tonal range.
        contrast: 1; lift: 0; chroma: 1
    }
    // Move through successively broader filter footprints instead of fading in a blurred still.
    ShaderEffect {
        anchors.fill: parent
        property variant fine: blur.halfTexture
        property variant mid: blur.quarterTexture
        property variant soft: blur.eighthTexture
        property variant wide: blur.coarseTexture
        property variant finalPass: blur.texture
        property real amount: reader.blurAmount
        property real lift: reader.light ? 0.43 : 0.062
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
    UiText {
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: reader.textInk
        y: Math.round(135 - height / 2)
        text: Ui.text('Legal')
        color: reader.ink
        font.pixelSize: 57; font.weight: Font.Medium
    }
    Item {
        x: 413; y: 195; width: 1094; height: 825
        clip: true
        opacity: reader.textInk
        UiText {
            id: body
            y: 20 - Math.round(reader.offset * Screen.devicePixelRatio) / Screen.devicePixelRatio
            width: parent.width
            text: LegalText.content
            textFormat: Text.PlainText
            color: reader.ink
            wrapMode: Text.Wrap
            lineHeightMode: Text.FixedHeight
            lineHeight: 36
            font.pixelSize: 29; font.weight: Font.Medium
            antialiasing: true
        }
        // Keep glyphs on the main surface. Only the two edge strips sample the backdrop.
        Repeater {
            model: 2
            ShaderEffect {
                width: parent.width; height: 78
                y: index ? parent.height - height : 0
                property variant background: blur.texture
                property real lift: reader.light ? 0.43 : 0.062
                property real amount: reader.blurAmount
                property real edgeIndex: index
                opacity: Math.min(1, (index ? reader.maximum - reader.offset : reader.offset) / height)
                fragmentShader: Dither.shader + "\n
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D background;
                    uniform lowp float qt_Opacity;
                    uniform highp float edgeIndex;
                    uniform highp float amount;
                    uniform highp float lift;
                    void main() {
                        highp vec2 p = qt_TexCoord0;
                        highp vec2 uv = (vec2(413.0,195.0+747.0*edgeIndex)+p*vec2(1094.0,78.0))/vec2(1920.0,1080.0);
                        highp vec4 c = texture2D(background, uv);
                        highp float luma = dot(c.rgb, vec3(.2126,.7152,.0722));
                        c.rgb = mix(c.rgb, vec3(.50*luma + lift*c.a) + .68*(c.rgb-luma), amount);
                        gl_FragColor = ditherSdr(c * (qt_Opacity * mix(1.0-p.y,p.y,edgeIndex)));
                    }"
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
