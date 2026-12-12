import QtQuick 2.9

// Run against elapsed time so the TV and high-refresh desktop previews use the same curve.
Timer {
    id: fade
    property bool active: false
    property real value: 0
    property int riseMs: 250
    property int fallMs: 250
    property bool spring: false
    property real fromValue: 0
    property double started: 0
    repeat: true
    interval: 8
    onActiveChanged: { fromValue = value; started = Date.now(); restart(); }
    onTriggered: {
        var t = Math.min(1, Math.max(0, (Date.now() - started) / (active ? riseMs : fallMs)));
        var progress = spring ? (1 - (1 + 6 * t) * Math.exp(-6 * t)) / (1 - 7 * Math.exp(-6))
                              : (1 - Math.cos(Math.PI * t)) / 2;
        value = fromValue + ((active ? 1 : 0) - fromValue) * progress;
        if (t === 1) stop();
    }
}
