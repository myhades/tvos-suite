import QtQuick 2.9
import "../../ui"

Item {
    id: player
    property var saver
    property var library: saver ? saver.snoopy : null
    property string token: ""
    readonly property string environment: saver ? saver.environment : "{}"
    function syncEnvironment() {
        if (token && library) library.request("/environment", {id:token, environment:JSON.parse(environment)});
    }
    onEnvironmentChanged: syncEnvironment()
    readonly property bool audible: !!saver && saver.soundEnabled
    property int soundRevision: 0
    function syncSound() {
        if (token && library) library.request("/sound", {
            id:token, enabled:audible, revision:++soundRevision
        });
    }
    onAudibleChanged: syncSound()
    property bool ready: false
    property bool starting: false
    property bool checking: false
    property bool loading: false
    property int shown: -1
    property int serial: 0
    property string yard: ""
    property bool holdRequested: false
    property bool yardLive: false
    readonly property bool frameReady: shown >= 0 || yardLive

    onLibraryChanged: begin()
    onSaverChanged: Qt.callLater(begin)
    function begin() {
        if (!saver || !library || starting || token) return;
        starting = true;
        var source = library;
        var initial = environment;
        source.request("/start", {hybrid:true, mono:Accessibility.mono, overlay:saver.onOverlay, opening:saver.opening,
                                  volume:saver.silentSession ? 0 : saver.sceneVolume,
                                  environment:JSON.parse(initial)}, function(result) {
            starting = false;
            if (!result || !result.id) { if (player.saver) player.saver.stop("start-failed"); return; }
            if (!player.saver || !player.saver.playing) {
                source.request("/stop", {id:result.id});
                return;
            }
            token = result.id;
            if (environment !== initial) syncEnvironment();
            probe();
        });
    }
    function freezeForExit() {
        exitDeadline.start();
        frozen.source = library.endpoint + "/exit-frame?id=" + token;
    }
    function finishFreeze() {
        if (!saver || !saver.preparingExit) return;
        exitDeadline.stop();
        if (frozen.status === Image.Ready) {
            frozen.visible = true;
            saver.beginExit();
        } else {
            // A missing plane must never turn into a black silhouette.
            saver.finish(saver.exitReason);
        }
    }
    Timer { id: exitDeadline; interval: 220; onTriggered: player.finishFreeze() }
    function endSession(reason) {
        if (library && token) library.request("/stop", {id:token, reason:reason});
        token = "";
    }
    Component.onDestruction: endSession("unloaded")
    property int missedProbes: 0

    function probe() {
        if (!token || checking || !saver) return;
        checking = true;
        library.request("/play?id=" + token + (saver.host.observer ? "&metrics=1" : ""), null, function(state) {
            checking = false;
            if (!saver || !saver.playing) return;
            // Allow transient loopback errors without tearing down the native plane.
            if (!state || typeof state.ended !== "boolean") {
                if (++missedProbes >= 5) saver.stop("status-unavailable");
                return;
            }
            missedProbes = 0;
            if (saver.host.observer && state.playhead >= 0)
                saver.host.observer.saverClock(state.playhead, state.hybrid);
            if (state.ended) {
                if (state && state.error) console.warn(state.error);
                saver.stop('player-ended');
            } else {
                if (yard !== (state.yard || "")) {
                    holdRequested = false;
                    plane.active = false;
                    yard = state.yard || "";
                    plane.active = !!yard;
                }
                yardLive = !!yard && state.live && plane.status === Loader.Ready;
                ready = state.ready && !yardLive;
                if (yardLive && state.hold && !holdRequested && !loading) {
                    holdRequested = true;
                    nextFrame(true);
                }
            }
        });
    }
    function nextFrame(force) {
        if ((!ready && !force) || loading) return;
        loading = true;
        var image = shown === 0 ? second : first;
        image.source = library.endpoint + "/frame?id=" + token + "&v=" + (++serial);
    }
    function loaded(index, state) {
        if (state === Image.Ready) shown = index;
        if (state === Image.Ready || state === Image.Error) loading = false;
    }

    Timer {
        running: player.token !== ""
        repeat: true
        interval: player.yard ? 100 : player.ready ? 250 : 70
        onTriggered: player.probe()
    }
    Timer {
        running: player.ready
        repeat: true
        interval: 40
        triggeredOnStart: true
        onTriggered: player.nextFrame()
    }
    Loader {
        id: plane
        active: false
        anchors.fill: parent
        source: "YardVideo.qml"
        onLoaded: item.start(player.yard)
    }
    Image {
        id: first
        anchors.fill: parent; cache: false; asynchronous: true
        visible: !player.yardLive && player.shown === 0
        onStatusChanged: player.loaded(0,status)
    }
    Image {
        id: second
        anchors.fill: parent; cache: false; asynchronous: true
        visible: !player.yardLive && player.shown === 1
        onStatusChanged: player.loaded(1,status)
    }
    Image {
        id: frozen
        anchors.fill: parent
        visible: false
        asynchronous: true
        cache: false
        onStatusChanged: if (status === Image.Ready || status === Image.Error) player.finishFreeze()
    }
}
