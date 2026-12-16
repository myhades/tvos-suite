import QtQuick 2.9

// Reserve the same fraction of space that the slider reveals, in either direction.
NumberAnimation {
    duration: 320
    easing.type: Easing.BezierSpline
    easing.bezierCurve: [.24, .08, .18, 1, 1, 1]
}
