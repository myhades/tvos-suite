import QtQuick 2.9
import "../design/motion/Curves.js" as Motion

// The ink switches on selection. Drive the surface by elapsed time even if the TV skips a frame.
Timer {
    property bool light: false
    property bool showing: false
    property bool ready: false
    readonly property real value: running ? mix : (light ? 1 : 0)
    Component.onCompleted: ready = true
    onLightChanged: if (ready && showing) begin(light)
    onShowingChanged: if (!showing) stop()
    function between(dark, bright) { return dark + (bright - dark) * value; }
    function colorAt(dark, bright) {
        return Qt.rgba(between(dark.r,bright.r), between(dark.g,bright.g),
                       between(dark.b,bright.b), between(dark.a,bright.a));
    }
    function tone(dark, bright) { return dark.times(1-value).plus(bright.times(value)); }
    interval: 1; repeat: true
    property real mix: 0
    property real fromMix: 0
    property double startedAt: 0
    readonly property var timing: Motion.timingForSamples(
        [0, 35, 74, 111, 167, 246, 329, 381, 440, 500],
        [0, .01, .10, .25, .50, .75, .90, .95, .99, 1])
    function begin(toLight) {
        fromMix = running ? mix : (toLight ? 0 : 1);
        mix = fromMix;
        startedAt = Date.now();
        start();
    }
    onTriggered: {
        var t = (Date.now() - startedAt) / timing.duration;
        if (t >= 1 || t < 0) { stop(); return; }
        mix = fromMix + ((light ? 1 : 0) - fromMix) * Motion.progressAt(timing, t);
    }
}
