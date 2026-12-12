import QtQuick 2.9

// Reversible 0..1 transitions on elapsed time, independent of the display refresh rate.
Timer {
    id: blend
    property bool active: false
    property bool animated: true
    property int inMs: 200
    property int outMs: inMs
    property real progress: 0
    property real from: 0
    property real durationMs: 0
    property double startedAt: 0
    property bool ready: false
    interval: 8; repeat: true
    Component.onCompleted: { progress = active ? 1 : 0; ready = true; }
    onActiveChanged: retarget()
    onOutMsChanged: if (running && !active) retarget()
    function retarget() {
        if (!ready) return;
        from = progress;
        var goal = active ? 1 : 0;
        durationMs = Math.abs(goal - from) * (active ? inMs : outMs);
        if (!animated || durationMs < 1) {
            stop(); progress = goal;
        } else {
            startedAt = Date.now(); restart();
        }
    }
    onTriggered: {
        var t = Math.max(0, Math.min(1, (Date.now() - startedAt) / durationMs));
        progress = from + ((active ? 1 : 0) - from) * (1 - Math.cos(Math.PI * t)) / 2;
        if (t >= 1) stop();
    }
}
