import QtQuick 2.9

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
    property bool ready: false
    property bool starting: false
    property bool checking: false
    property bool loading: false
    property int shown: -1
    property int serial: 0
    readonly property bool frameReady: shown >= 0

    onLibraryChanged: begin()
    onSaverChanged: Qt.callLater(begin)
    function begin() {
        if (!saver || !library || starting || token) return;
        starting = true;
        var source = library;
        var initial = environment;
        source.request("/start", {volume:saver.sceneVolume, environment:JSON.parse(initial)}, function(result) {
            starting = false;
            if (!result || !result.id) { if (player.saver) player.saver.stop(); return; }
            if (!player.saver || !player.saver.playing) {
                source.request("/stop", {id:result.id});
                return;
            }
            token = result.id;
            if (environment !== initial) syncEnvironment();
            probe();
        });
    }
    Component.onDestruction: if (library && token) library.request("/stop", {id:token})

    function probe() {
        if (!token || checking) return;
        checking = true;
        library.request("/play?id=" + token, null, function(state) {
            checking = false;
            if (!saver || !saver.playing) return;
            if (!state || state.ended) {
                if (state && state.error) console.warn(state.error);
                saver.stop();
            } else ready = state.ready;
        });
    }
    function nextFrame() {
        if (!ready || loading) return;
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
        interval: player.ready ? 750 : 100
        onTriggered: player.probe()
    }
    Timer {
        running: player.ready
        repeat: true
        interval: 40
        triggeredOnStart: true
        onTriggered: player.nextFrame()
    }
    Image {
        id: first
        anchors.fill: parent; cache: false; asynchronous: true
        visible: player.shown === 0
        onStatusChanged: player.loaded(0,status)
    }
    Image {
        id: second
        anchors.fill: parent; cache: false; asynchronous: true
        visible: player.shown === 1
        onStatusChanged: player.loaded(1,status)
    }
}
