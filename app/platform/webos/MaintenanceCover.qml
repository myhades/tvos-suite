import QtQuick 2.9
import Eos.Window 0.1
import "../../setup" as Setup
import "../../setup/greeting/SetupMark.js" as Mark

// Runs from a private snapshot, outside the SAM card and the replaced IPK.
WebOSWindow {
    id: cover
    appId: "io.github.myhades.tvossuite.cover"
    windowType: "_WEBOS_WINDOW_TYPE_FLOATING"
    flags: Qt.Window | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    width: 1920; height: 1080; visible: true; color: "black"
    readonly property bool updating: readProgress() > 0
    function readProgress() {
        var request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("progress"), false);
        request.send();
        return Number(request.responseText) || 0;
    }
    Setup.UpdateMark { id: update; onFinished: cover.notify("ready") }
    Timer {
        interval: 250; repeat: true
        running: cover.updating && cover.started && update.progress < 100
        onTriggered: update.progress = Math.max(update.progress, cover.readProgress())
    }
    Setup.SetupMark { id: logo; visible: false }
    property bool started: false
    property bool counting: false
    function notify(name) {
        var request = new XMLHttpRequest();
        request.open("PUT", Qt.resolvedUrl(name), false);
        request.send("1");
    }
    onFrameSwapped: {
        if (!started) {
            started = true;
            if (logo.status === Image.Error) { Qt.quit(); return; }
            notify("black");
            if (updating) update.start(); else pause.start();
        } else if (logo.visible && logo.status === Image.Ready && !counting) {
            counting = true;
            minimum.start();
        }
    }
    Timer { id: pause; interval: Mark.restartBlackMs; onTriggered: logo.visible = true }
    Timer { id: minimum; interval: Mark.whiteMinimumMs(); onTriggered: cover.notify("ready") }
    // Even if the worker vanishes, never leave an orphan covering the TV.
    Timer { running: true; interval: 180000; onTriggered: Qt.quit() }
}
