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
    property bool elapsed: false
    property bool requested: false
    function handoff() {
        if (coverProbe && prepared && started && !requested) {
            requested = true;
            Mark.releaseCover(coverProbe, minimum);
        }
    }
    onPreparedChanged: handoff()
    Connections {
        target: screen.Window.window
        enabled: !screen.started
        onFrameSwapped: {
            screen.started = true;
            if (screen.coverProbe) screen.handoff();
            else local.start();
        }
    }
    Timer { id: minimum; onTriggered: screen.elapsed = true }
    Item {
        id: marks
        Setup.SetupMark { visible: !!screen.coverProbe }
        Setup.UpdateMark {
            id: local
            visible: !screen.coverProbe
            progress: screen.prepared ? 100 : 90
            onFinished: screen.elapsed = true
        }
    }
    SequentialAnimation {
        running: screen.elapsed && screen.prepared
        NumberAnimation { target: marks; property: "opacity"; to: 0; duration: 380; easing.type: Easing.InOutSine }
        ScriptAction { script: screen.finished() }
    }
}
