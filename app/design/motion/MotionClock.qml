import QtQuick 2.9

Timer {
    id: clock
    property real elapsed: 0
    property real duration: 0
    property double started: 0
    property int maxStep: 0
    signal finished()
    interval: 8; repeat: true
    function play(ms) {
        duration = ms; elapsed = 0; started = Date.now(); restart();
    }
    onTriggered: {
        var age = Date.now() - started;
        if (maxStep > 0 && age > elapsed + maxStep) {
            started += age - elapsed - maxStep;
            age = elapsed + maxStep;
        }
        elapsed = age < 0 ? duration : Math.min(duration, age);
        if (elapsed === duration) { stop(); finished(); }
    }
}
