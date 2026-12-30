import QtQuick 2.9
import "Curves.js" as Curves

// The owner decides where focus should settle. A new destination starts
// at the rendered position, without queueing the previous animation.
// Keep native Bezier tracks short. Long splines corrupted the heap in Qt 5.15.2.
NumberAnimation {
    property var timing: Curves.listScroll
    // At 15 steps/s the ordinary tail leaves focus several rows offscreen.
    property bool accelerated: false
    duration: accelerated ? Math.round(timing.duration / 3) : timing.duration
    easing.type: Easing.Bezier
    easing.bezierCurve: timing.curve
}
