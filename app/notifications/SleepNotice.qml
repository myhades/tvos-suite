import QtQuick 2.9
import "../ui"
import "NoticeTypography.js" as Typography

Item {
    id: banner
    property string preference
    property double deadline
    property real remainingMs: 20000
    // Sample the absolute deadline only while the banner is on screen. Clearing
    // the timer freezes both the digits and the sweep during the handoff.
    Timer {
        running: banner.visible && banner.deadline > 0 && banner.remainingMs > 0
        interval: 16; repeat: true; triggeredOnStart: true
        onTriggered: banner.remainingMs = Math.max(0, Math.min(20000, banner.deadline - Date.now()))
    }
    readonly property int seconds: Math.max(1, Math.min(19, Math.floor(remainingMs / 1000)))
    // The old number starts shrinking *before* the boundary. The incoming
    // number starts growing at the boundary, in sync with the arc.
    readonly property real phase: {
        if (Accessibility.reduced || remainingMs < 1000) return 1000
        var elapsed = 1000 - remainingMs % 1000
        if (elapsed > 855 && seconds > 1) return elapsed - 1000
        return seconds === 19 ? 1000 : elapsed
    }
    // Retail shrinks the whole value, then springs its replacement into place.
    readonly property real digitScale: {
        if (phase < 0) return -phase / 145
        if (phase >= 375) return 1
        var t = phase / 1000
        return 1 - Math.exp(-13 * t) * Math.cos(13 * t)
    }
    readonly property var instruction: Ui.text("Press %1 to cancel", "\ufffc").split("\ufffc")
    implicitWidth: Math.max(360, Math.ceil(copy.implicitWidth) + 146)
    SymbolIcon {
        anchors.verticalCenter: parent.verticalCenter
        x: 14; width: 42; height: 44
        symbol: "power"; ink: "#00daca"
    }
    Column {
        id: copy
        x: 70; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1; spacing: 1
        UiText {
            text: Ui.text("TV turning off soon")
            font: Style.face(23, Font.Bold)
            color: "white"
        }
        Row {
            spacing: Style.inlineKeySpacing
            opacity: .41
            UiText {
                text: banner.instruction[0].trim()
                font: Style.face(23, Typography.bodyWeight); color: "white"
            }
            RemoteKeyHint { preference: banner.preference; width: 23 }
            UiText {
                text: banner.instruction[1].trim()
                font: Style.face(23, Typography.bodyWeight); color: "white"
            }
        }
    }
    ShaderEffect {
        width: 62; height: width
        anchors.right: parent.right; anchors.rightMargin: 9
        anchors.verticalCenter: parent.verticalCenter
        property real remaining: banner.remainingMs / 20000
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform highp float remaining;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 p = (qt_TexCoord0 - .5) * 62.;
                highp float angle = 6.2831853 * remaining;
                highp float arc = mod(atan(p.x,-p.y)+6.2831853,6.2831853);
                highp float ring = abs(length(p)-27.4);
                highp float caps = min(length(p+vec2(0.,27.4)),length(p-27.4*vec2(sin(angle),-cos(angle))));
                lowp float light = arc <= angle ? 1. : 1.-smoothstep(2.,3.,caps);
                gl_FragColor = mix(vec4(.17,.39,.39,.88),vec4(.37,.91,.89,1.),light)
                             * (1.-smoothstep(2.,3.,ring))*qt_Opacity;
            }"
        UiText {
            anchors.centerIn: parent
            text: banner.seconds
            scale: banner.digitScale
            opacity: banner.phase < 0 ? banner.digitScale : 1
            color: "white"; font: Style.face(33, Font.Bold)
        }
    }
}
