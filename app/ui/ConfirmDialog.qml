import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
import "."
import "../design/materials/Dither.js" as Dither
import "../design/materials/MenuBlur.js" as MenuBlur
import "../design/materials/GlassLighting.js" as Lighting

Item {
    id: dialog
    signal dismissed()
    property Item sceneSource
    property bool lightAppearance: false
    property real blurScale: 1
    AppearanceFade { id: appearance; light: dialog.lightAppearance; showing: dialog.blocking }
    readonly property var material: ({
        blur: appearance.between(Styles.alertDark.blur, Styles.alertLight.blur),
        band: appearance.between(Styles.alertDark.band, Styles.alertLight.band),
        bend: appearance.between(Styles.alertDark.bend, Styles.alertLight.bend),
        tone: appearance.tone(Styles.alertDark.tone, Styles.alertLight.tone)
    })
    property real refraction: material.bend
    property real reveal: 0
    readonly property real restingScale: Accessibility.reduced ? 1 : 0.86
    property real zoom: restingScale
    property bool showFocus: false
    property bool keepHomeStatus: false
    property var acceptAction: null
    property bool prepared: false
    property var notices: []
    property bool deferNotices: false
    onDeferNoticesChanged: if (!deferNotices && notices.length) Qt.callLater(showNextNotice)
    property string heading: ""
    property string message: ""
    readonly property int addressStart:message.lastIndexOf("\n\nhttp://")
    property string actionLabel: ""
    property string actionRole: "normal"
    property string noticeRole: "normal"
    property var stackedActions: []
    property var pendingActions: null
    property string dismissLabel: ""
    property string dismissRole: "primary"
    readonly property bool stacked: stackedActions.length > 0
    property bool shown: false
    function hoverItem() { return actionButtons.itemAt(choice); }
    property int choice: 0
    readonly property string selectedLabel: stacked ? (stackedActions[choice] || {}).label || dismissLabel :
                                            singleButton || choice===1 ? actionLabel : Ui.text("Cancel")
    readonly property bool singleButton: actionRole === "notice"
    readonly property bool blocking: prepared || motion.running
    readonly property bool active: blocking || veilMotion.running
    visible: active

    function prepare(title, detail, action, role, callback) {
        keepHomeStatus = false;
        pendingActions = null;
        settle.stop();
        stackedActions = [];
        heading = title;
        message = detail;
        actionLabel = action;
        actionRole = role;
        showFocus = false;
        choice = 0;
        acceptAction = callback;
        prepared = true;
    }
    function presentActions(title, detail, actions, options) {
        // Only a running exit can deliver a stop signal. The last interpolated
        // opacity can remain slightly positive after the animation has ended.
        if (!shown && motion.running) {
            prepared = true;
            pendingActions = {title:title, detail:detail, actions:actions, options:options};
            return;
        }
        showActions(title, detail, actions, options);
    }
    function showActions(title, detail, actions, options) {
        prepare(title, detail, '', 'normal', null);
        keepHomeStatus = !!(options && options.keepHomeStatus);
        stackedActions = actions;
        dismissRole = options && options.dismissRole || "primary";
        dismissLabel = options && options.dismissLabel || Ui.text("Cancel");
        choice = options && options.focusFirst ? 0 : actions.length;
        present(false);
    }
    function navigate(key) {
        if (!shown || singleButton) return;
        if (stacked) {
            if (key === Qt.Key_Up) choice = Math.max(0, choice - 1);
            if (key === Qt.Key_Down) choice = Math.min(stackedActions.length, choice + 1);
        } else if (key === Qt.Key_Left || key === Qt.Key_Right) {
            choice = key === Qt.Key_Right ? 1 : 0;
        }
    }
    function alert(title, detail) {
        if ((prepared && singleButton && heading === title && message === detail) ||
            notices.some(function (n) { return n.title === title && n.detail === detail; })) return;
        notices = notices.concat([{title: title, detail: detail}]);
        showNextNotice();
    }
    function showNextNotice() {
        if (deferNotices || active || !notices.length) return;
        var next = notices[0];
        notices = notices.slice(1);
        prepare(next.title, next.detail, Ui.text('OK'), 'notice', null);
        present(false);
    }
    onActiveChanged: if (!active && notices.length) Qt.callLater(showNextNotice)
    function present(afterMenu) {
        if (!prepared || shown || settle.running) return;
        settle.interval = afterMenu ? 210 : 350;
        settle.start();
    }
    function dismiss(accept) {
        pendingActions = null;
        var wasShown = shown;
        var callback = null;
        if (shown && accept) {
            if (stacked && choice < stackedActions.length) callback = stackedActions[choice].act;
            else if (!stacked && choice === 1) callback = acceptAction;
        }
        settle.stop();
        initialFocus.stop();
        shown = false;
        acceptAction = null;
        prepared = false;
        if (callback) callback();
        if (wasShown) dismissed();
    }
    onChoiceChanged: if (shown) { initialFocus.stop(); showFocus = true; }
    onShownChanged: {
        motion.stop();
        fade.to = shown ? 1 : 0;
        // tvOS 27.2 Reset. The ink settles well before the last few
        // pixels of expansion. On dismissal the glass contracts first.
        fade.duration = shown ? 210 : 250;
        fade.easing.bezierCurve = shown ? [0.26,0,0.18,1,1,1] : [0.33,0,0.18,1,1,1];
        sizeChange.to = shown ? 1 : restingScale;
        sizeChange.duration = shown ? 365 : 280;
        sizeChange.easing.bezierCurve = shown ? [0.16,0.73,0.22,1,1,1] : [0.25,0.77,0.38,1,1,1];
        motion.start();
        if (shown) initialFocus.restart();
    }
    ParallelAnimation {
        id: motion
        onStopped: {
            if (dialog.shown) return;
            dialog.reveal = 0;
            dialog.zoom = dialog.restingScale;
            var next = dialog.pendingActions;
            if (next) dialog.showActions(next.title, next.detail, next.actions, next.options);
        }
        NumberAnimation { id: fade; target: dialog; property: "reveal"; easing.type: Easing.Bezier }
        NumberAnimation { id: sizeChange; target: dialog; property: "zoom"; easing.type: Easing.Bezier }
    }
    Timer { id: initialFocus; interval: 370; onTriggered: dialog.showFocus = true }
    Timer { id: settle; interval: 210; onTriggered: if (dialog.prepared) dialog.shown = true }

    Rectangle {
        id: veil
        anchors.fill: parent
        color: "black"
        opacity: dialog.prepared ? 0.45 : 0
        Behavior on opacity { NumberAnimation { id: veilMotion; duration: 650; easing.type: Easing.Bezier; easing.bezierCurve: [0.25,0.04,0.24,1,1,1] } }
    }
    MouseArea {
        anchors.fill: parent
        enabled: dialog.active
        acceptedButtons: Qt.AllButtons
        onClicked: if (mouse.button === Qt.RightButton) dialog.dismiss(false)
        onWheel: wheel.accepted = true
    }

    Item {
        id: panel
        anchors.centerIn: parent
        width: (dialog.singleButton || dialog.stacked ? 502 : 586) + Style.compactStep * 22; height: content.y + content.height + 31
        // Prepare the text atlas and live sample during the dimmer and menu handoff.
        // Under one output code value, the panel is visually transparent but participates in Qt's render pass.
        opacity: dialog.prepared ? Math.max(0.002, dialog.reveal) : dialog.reveal
        scale: dialog.zoom; transformOrigin: Item.Center
        Shadow {
            shapeW: panel.width; shapeH: panel.height
            radius: 65; blur: 266; dy: 4; strength: 0.24
            ditherLevels: dialog.lightAppearance ? 85 : 51
        }
        GlassSample {
            id: sample
            blurScale: dialog.blurScale * dialog.material.blur
            readonly property int bleed: Math.ceil(34 * dialog.blurScale * Styles.alertDark.blur + Styles.alertLight.bend + 3)
            blurInset: bleed
            kernel: MenuBlur.dialogShader
            sceneSource: dialog.blocking ? dialog.sceneSource : null
            captureRect: Qt.rect(panel.x - bleed, panel.y - bleed, panel.width + 2 * bleed, panel.height + 2 * bleed)
        }
        // Only the backdrop is filtered. Text and button edges render at window resolution.
        ShaderEffect {
            anchors.fill: parent
            property variant source: sample
            property real blurScale: sample.blurScale
            readonly property real rimBand: dialog.material.band
            readonly property vector3d tone: Accessibility.opaque ? Qt.vector3d(0,0,appearance.between(.12,.92)) :
                Accessibility.contrast ? appearance.tone(Qt.vector3d(.10,.24,.055), Qt.vector3d(.14,.20,.78)) : dialog.material.tone
            property real bend: dialog.refraction
            property size sizePx: Qt.size(width, height)
            property real blurInset: sample.bleed
            property size blurExtent: Qt.size(sample.captureRect.width, sample.captureRect.height)
            property real zoom: panel.scale
            property real dimmer: veil.opacity
            property bool light: dialog.lightAppearance
            property real cornerExtent: dialog.singleButton || dialog.stacked ? 92 : 90
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform highp float blurScale;
                uniform highp float bend;
                uniform highp vec2 sizePx;
                uniform highp float zoom;
                uniform lowp float dimmer;
                uniform bool light;
                uniform highp float cornerExtent;
                uniform highp float rimBand;
                uniform mediump vec3 tone;
                uniform lowp float qt_Opacity;
                " + MenuBlur.dialogShader + Lighting.shader + Lighting.panelTone + Lighting.alertRim + Dither.shader + "
                void main() {
                    highp vec2 halfSize = sizePx * 0.5;
                    highp vec2 p = (qt_TexCoord0 - 0.5) * sizePx;
                    // Cubic corner arcs meet the flat sides with continuous curvature.
                    highp float corner = min(cornerExtent, min(halfSize.x, halfSize.y));
                    highp vec2 q = abs(p) - halfSize + corner;
                    highp vec3 contour = continuousContour(q, vec2(corner), vec2(3.0), sign(p));
                    highp float d = contour.z;
                    highp vec2 normal = contour.xy;
                    lowp float a = clamp(0.5 - d, 0.0, 1.0) * qt_Opacity;
                    if (a <= 0.0) { gl_FragColor = vec4(0.0); return; }
                    highp float depth = max(-d, 0.0);
                    highp vec2 uv = 0.5 + zoom * (p - normal * glassBend(depth, rimBand, bend)) / blurExtent;
                    lowp vec3 ground = blurMenu(uv, vec2(0.0, blurScale / blurExtent.y));
                    // The scene source precedes the animated dimmer. The transmission
                    // coefficients are calibrated with its settled 45% scrim.
                    mediump vec3 body = transmitPanel(ground * ((1.0 - dimmer) / 0.55), tone);
                    body = alertReflection(body, ground, normal, depth, light);
                    gl_FragColor = ditherSdr(vec4(clamp(body, 0.0, 1.0) * a, a));
                }"
        }
        Column {
            id: content
            readonly property int textInset: 16
            x: 31; y: dialog.singleButton || dialog.stacked ? 48 : 46; width: parent.width - 2 * x
            spacing: 16
            UiText {
                x: content.textInset; width: parent.width - 2 * x
                horizontalAlignment: Text.AlignLeft
                font: Style.alertTitle
                color: dialog.lightAppearance ? 'black' : 'white'; text: dialog.heading; textFormat: Text.PlainText
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            }
            Column {
                width: parent.width
                UiText {
                    id: bodyText
                    // Keep the blank paragraph line. The centered address starts on its own line.
                    x: content.textInset; width: parent.width - 2 * x
                    horizontalAlignment: Text.AlignLeft
                    font: dialog.singleButton || dialog.stacked ? Style.alertBody : Style.alertWideBody
                    color: dialog.lightAppearance ? Qt.rgba(0, 0, 0, 0.75) : Qt.rgba(1, 1, 1, 0.65); text: dialog.addressStart<0 ? dialog.message : dialog.message.slice(0,dialog.addressStart+1)
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }
                UiText {
                    visible:dialog.addressStart>=0
                    width:parent.width; horizontalAlignment:Text.AlignHCenter
                    font:bodyText.font; color:bodyText.color
                    text:visible ? dialog.message.slice(dialog.addressStart+2) : ""
                    fontSizeMode:Text.HorizontalFit; minimumPixelSize:18
                }
            }
            Grid {
                id: buttons
                columns: dialog.stacked || dialog.singleButton ? 1 : 2
                width: parent.width; spacing: dialog.stacked ? 16 : 24; topPadding: dialog.singleButton ? 25 : 22
                Repeater {
                    id: actionButtons
                    model: dialog.stacked ? dialog.stackedActions.map(function(a){return a.label;}).concat([dialog.dismissLabel]) :
                           dialog.singleButton ? [dialog.actionLabel] : [Ui.text("Cancel"), dialog.actionLabel]
                    delegate: Item {
                        id: button
                        readonly property string role: dialog.singleButton ? dialog.noticeRole : dialog.stacked ?
                            (index < dialog.stackedActions.length ? dialog.stackedActions[index].role : dialog.dismissRole) :
                            (index === 1 ? dialog.actionRole : "normal")
                        readonly property bool neutral: role === "normal"
                        readonly property color accent: button.role === "destructive" ? (dialog.lightAppearance ? "#ff383c" : "#ff4245") : "#0091ff"
                        readonly property color ink: button.role === "destructive" ? (dialog.lightAppearance ? Qt.rgba(accent.r, accent.g, accent.b, 0.75) : "#ff4f53")
                                                                                         : (dialog.lightAppearance ? "#003d72" : "#00aeff")
                        readonly property bool highlighted: dialog.showFocus && dialog.choice === index
                        readonly property real emphasis: focusMotion.progress * (dialog.shown ? 1 : dialog.reveal * 0.78)
                        TimedBlend {
                            id: focusMotion
                            active: button.highlighted
                            animated: dialog.shown
                            inMs: 96; outMs: 195
                        }
                        width: buttons.columns === 1 ? content.width : (content.width - buttons.spacing) / 2; height: 66
                        Item {
                            anchors.centerIn: parent
                            width: parent.width + 8 * button.emphasis
                            height: parent.height + 8 * button.emphasis
                            Shadow {
                                visible: opacity > 0; opacity: button.emphasis
                                shapeW: parent.width; shapeH: parent.height
                                radius: shapeH / 2; blur: 46; dy: 12; strength: 0.203
                            }
                            ShaderEffect {
                                anchors.fill: parent
                                property size sizePx: Qt.size(width, height)
                                // Neutral light buttons pass through a darker tint as focus moves.
                                readonly property bool neutralLight: button.neutral && dialog.lightAppearance
                                property color idle: button.neutral ? (neutralLight ? Qt.rgba(0,0,0,Styles.button.lightFill.a + 0.13 * Math.min(button.emphasis / 0.4, 1))
                                                                                    : Styles.button.darkFill)
                                                                    : Qt.rgba(button.accent.r,button.accent.g,button.accent.b,Styles.button.accentAlpha)
                                property color lit: button.neutral ? Styles.button.focus : button.accent
                                property real lipOpacity: button.neutral ? 0.94 : 0.84
                                property real fill: neutralLight ? Math.pow(Math.max(0,(button.emphasis - 0.4) / 0.6), 1.35) : button.emphasis
                                fragmentShader: "
                                    varying highp vec2 qt_TexCoord0;
                                    uniform highp vec2 sizePx;
                                    uniform lowp vec4 idle;
                                    uniform lowp vec4 lit;
                                    uniform lowp float fill;
                                    uniform lowp float lipOpacity;
                                    uniform lowp float qt_Opacity;
                                    void main() {
                                        highp vec2 p = abs((qt_TexCoord0 - 0.5) * sizePx);
                                        highp float r = sizePx.y * 0.5;
                                        highp float depth = r - length(vec2(max(0.0, p.x - (sizePx.x * 0.5 - r)), p.y));
                                        lowp float lip = mix(lipOpacity, 1.0, smoothstep(0.0, 4.5, depth));
                                        gl_FragColor = mix(idle, lit, fill * lip) * clamp(depth + 0.5, 0.0, 1.0) * qt_Opacity;
                                    }"
                            }
                        }
                        UiText {
                            anchors.centerIn: parent; text: modelData
                            font: Style.alertAction
                            scale: Math.min(1 + 0.025 * button.emphasis, (button.width - 30) / Math.max(1, implicitWidth))
                            color: {
                                var idle = button.neutral ? (dialog.lightAppearance ? Qt.rgba(0,0,0,1) : Qt.rgba(1,1,1,1)) : button.ink;
                                var on = button.neutral ? 0 : 1;
                                return Qt.rgba(idle.r + (on-idle.r) * button.emphasis,
                                               idle.g + (on-idle.g) * button.emphasis,
                                               idle.b + (on-idle.b) * button.emphasis, idle.a + (1-idle.a) * button.emphasis);
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; enabled: dialog.shown; hoverEnabled: true
                            onPositionChanged: dialog.choice = index
                            onClicked: { dialog.choice = index; dialog.dismiss(true); }
                        }
                    }
                }
            }
        }
    }
}
