import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "."
import "../shelf"

Item {
    id: pill
    property string label: ''
    property bool playIcon: false
    property bool focused: false
    property bool pressed: false
    property variant backdrop
    property real backdropY: 0

    // Incoming focus rises quickly. The departing button takes longer to settle into its dark material.
    readonly property real highlight: response.value
    FilmControlFade {
        id: response
        active: pill.focused; spring: true
        riseMs: 120; fallMs: 510
    }
    property real pressScale: pressed ? 0.98 : 1
    Behavior on pressScale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    scale: pressScale

    ShaderEffect {
        anchors.centerIn: parent
        width: pill.width + 16 * pill.highlight; height: pill.height + 8 * pill.highlight
        property variant background: pill.backdrop
        property size plateSize: Qt.size(width, height)
        property point cropOrigin: Qt.point(64 + x, 64 + pill.backdropY + y)
        property real emphasis: pill.highlight
        readonly property real shade: Styles.movieAction.shade
        readonly property real focusWhite: Styles.movieAction.focusWhite
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D background;
            uniform highp vec2 plateSize;
            uniform highp vec2 cropOrigin;
            uniform lowp float emphasis;
            uniform lowp float shade;
            uniform lowp float focusWhite;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 point = qt_TexCoord0 * plateSize;
                highp float r = plateSize.y * 0.5;
                highp vec2 d = abs(point - plateSize * 0.5) - vec2(plateSize.x * 0.5 - r, 0.0);
                highp float coverage = clamp(r + 0.5 - length(max(d, 0.0)), 0.0, 1.0);
                highp vec2 crop = cropOrigin + point;
                lowp vec3 frost = texture2D(background, crop / vec2(512.0, 308.0)).rgb;
                lowp float transmission = clamp(0.55 - (crop.y - 64.0) * 0.0013, 0.0, 1.0);
                lowp vec3 base = frost * transmission;
                lowp vec3 color = mix(base * shade, mix(base, vec3(1.0), focusWhite), emphasis);
                gl_FragColor = vec4(color, 1.0) * (coverage * qt_Opacity);
            }"
    }

    Row {
        anchors.centerIn: parent
        spacing: 12
        scale: 1 + 0.04 * pill.highlight
        Canvas {
            visible: pill.playIcon
            width: 28; height: 30
            anchors.verticalCenter: parent.verticalCenter
            property color fill: caption.color
            onFillChanged: requestPaint()
            onPaint: {
                var ctx = getContext('2d');
                ctx.reset(); ctx.fillStyle = fill;
                ctx.beginPath(); ctx.moveTo(3, 2); ctx.lineTo(3, 28); ctx.lineTo(26, 15);
                ctx.closePath(); ctx.fill();
            }
        }
        UiText {
            id: caption
            text: pill.label
            font.weight: Font.DemiBold; font.pixelSize: 29
            color: Qt.rgba(1 - pill.highlight, 1 - pill.highlight, 1 - pill.highlight, 1)
        }
    }
}
