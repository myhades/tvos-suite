import QtQuick 2.9
import "../design/motion/Curves.js" as Curves

Timer {
    id: clock
    property real value: 0
    property real initial: 0
    property real goal: 0
    property var timing
    property double begins: 0
    property real duration: 0
    property int settle: 0
    interval: 8; repeat: true
    signal finished()
    function travel(from, to, curve, delay, hold) {
        stop(); value = from;
        initial = from; goal = to; timing = curve;
        begins = Date.now() + delay;
        duration = curve.duration * Math.abs(to - from);
        settle = hold;
        start();
    }
    onTriggered: {
        var ms = Date.now() - begins;
        if (ms < 0) return;
        value = ms >= duration ? goal : initial + (goal - initial) * Curves.progressAt(timing, ms / duration);
        if (ms >= duration + settle) { stop(); finished(); }
    }
}
