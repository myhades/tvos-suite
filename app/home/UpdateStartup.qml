import QtQuick 2.9
import QtQuick.Window 2.3
import "../setup" as Setup
import "../setup/greeting/SetupMark.js" as Mark

Rectangle {
    id: screen
    color: "black"
    property string coverProbe: ""
    property bool prepared: false
    signal finished()
    property bool started: false
    Connections {
        target: screen.Window.window
        enabled: !minimum.running && !screen.elapsed
        onFrameSwapped: {
            if (!screen.started) {
                screen.started = true;
                if (screen.coverProbe) Mark.releaseCover(screen.coverProbe, minimum);
                else pause.start();
            } else if (logo.visible && !minimum.running && !screen.elapsed) {
                minimum.start();
            }
        }
    }
    Timer { id: pause; interval: Mark.restartBlackMs; onTriggered: logo.visible = true }
    Timer { id: minimum; interval: Mark.whiteMinimumMs(); onTriggered: screen.elapsed = true }
    property bool elapsed: false
    Setup.SetupMark { id: logo; visible: !!screen.coverProbe }
    SequentialAnimation {
        running: screen.elapsed && screen.prepared
        NumberAnimation { target: logo; property: "opacity"; to: 0; duration: 380; easing.type: Easing.InOutSine }
        ScriptAction { script: screen.finished() }
    }
}
