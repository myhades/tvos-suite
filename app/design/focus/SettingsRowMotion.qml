import QtQuick 2.9
import "../../ui"

QtObject {
    id: motion
    property bool highlighted: false
    property bool pressed: false
    property real fill: highlighted ? 1 : 0
    property real outset: !Accessibility.reduced && highlighted ? (pressed ? 1 : 4) : 0
    Behavior on fill { NumberAnimation { duration: motion.highlighted ? 82 : 65; easing.type: Easing.OutQuad } }
    Behavior on outset {
        NumberAnimation {
            duration: motion.pressed ? 82 : motion.highlighted ? 105 : 125
            easing.type: Easing.Bezier
            easing.bezierCurve: [0.20, 0.0, 0.24, 1.0, 1.0, 1.0]
        }
    }
}
