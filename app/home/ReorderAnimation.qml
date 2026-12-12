import QtQuick 2.9

NumberAnimation {
    duration: 320
    easing.type: Easing.Bezier
    easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1]
}
