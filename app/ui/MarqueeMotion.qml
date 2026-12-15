import QtQuick 2.9

// Share a clock between adjacent labels. Shorter runs wait at their origin.
QtObject {
    id: motion
    property real distance: 0
    property real speed: 45
    property real offset: 0
    property int initialDelay: 2000
    property int repeatDelay: 3000
    property bool ready: false

    function reset() {
        if (!ready) return
        delay.stop()
        scroll.stop()
        offset = 0
        if (distance > 0 && speed > 0) {
            delay.interval = initialDelay
            delay.start()
        }
    }
    Component.onCompleted: { ready = true; reset() }
    onDistanceChanged: reset()
    onSpeedChanged: reset()
    property Timer delay: Timer {
        onTriggered: {
            move.to = motion.distance
            move.duration = Math.max(1, Math.round(1000 * motion.distance / motion.speed))
            scroll.start()
        }
    }
    property SequentialAnimation scroll: SequentialAnimation {
        NumberAnimation {
            id: move
            target: motion; property: "offset"; from: 0
            easing.type: Easing.Linear
        }
        ScriptAction {
            script: {
                motion.offset = 0
                delay.interval = motion.repeatDelay
                delay.start()
            }
        }
    }
}
