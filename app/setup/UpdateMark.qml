import QtQuick 2.9
import "greeting/SetupMark.js" as Mark

Item {
    id: screen
    property int progress: 0
    signal finished()
    function start() { pause.start(); }

    SetupMark { id: logo; visible: false }
    Timer { id: pause; interval: Mark.restartBlackMs; onTriggered: { logo.visible = true; before.start(); } }
    Timer { id: before; interval: Mark.whiteMinimumMs(); onTriggered: track.visible = true }
    Rectangle {
        id: track
        visible: false
        width: 384; height: 10; radius: height / 2
        x: Mark.centerX - width / 2; y: Mark.centerY + 214
        color: "#555555"
        property real value: 0
        Rectangle {
            height: parent.height; radius: height / 2; color: "white"
            width: parent.width * track.value / 100
        }
        NumberAnimation {
            id: move
            target: track; property: "value"
            easing.type: Easing.OutSine
            onStopped: if (track.value >= 100) complete.start()
        }
        function advance() {
            if (!visible || screen.progress <= value) return;
            move.stop();
            move.to = Math.min(100, screen.progress);
            // Stage estimates are capped until the installer reports the next milestone.
            move.duration = screen.progress === 100 ? (value ? 450 : 1800) :
                            screen.progress <= 25 ? 12000 : screen.progress <= 70 ? 20000 : 10000;
            move.start();
        }
        onVisibleChanged: advance()
    }
    onProgressChanged: track.advance()
    Timer { id: complete; interval: 350; onTriggered: { track.visible = false; after.start(); } }
    Timer { id: after; interval: Mark.whiteMinimumMs(); onTriggered: screen.finished() }
}
