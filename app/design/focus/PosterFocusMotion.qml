import QtQuick 2.9
import "../../ui"
import "FocusMotion.js" as Motion

Timer {
    property bool focused: false
    property bool pressed: false
    property bool portrait: false
    property bool useTileCurve: false
    property real posterHeight
    property real amount: 0
    property real from: 0
    property double started: 0
    property real pressAmount: pressed ? 1 : 0
    property real focusLift: portrait ? 0 : -7
    property real zoomGain: portrait ? 0.1 : 0.063
    readonly property real lift: Accessibility.reduced ? 0 : focusLift * amount
    readonly property real zoom: Accessibility.reduced ? 1 : 1 + amount * (zoomGain - 0.025 * pressAmount)
    readonly property real topOffset: lift - (zoom - 1) * posterHeight / 2

    interval: 1; repeat: true
    Behavior on pressAmount { NumberAnimation { duration: 100; easing.type: Easing.OutQuad } }
    onFocusedChanged: {
        from = amount;
        started = Date.now();
        restart();
    }
    onTriggered: {
        var elapsed = Math.max(0, Date.now() - started);
        var progress = useTileCurve ? Motion.tileProgress(focused, elapsed) : Motion.posterProgress(focused, elapsed);
        amount = from + ((focused ? 1 : 0) - from) * progress;
        if (progress === 1) stop();
    }
}
