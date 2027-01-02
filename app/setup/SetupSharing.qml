import QtQuick 2.9
import "../ui"

Item {
    id:share
    property var backend
    property var strings
    property bool photoRequested
    property bool watchingKey
    property bool requested:false
    property var details:null
    property bool busy:false
    readonly property bool available:!!details && !!details.url
    readonly property bool keyAdded:available && !!details.keyAdded
    readonly property string label:available && !busy ? strings.viewSharing : strings.openSharing
    signal credentials(string message)
    signal photoHint(string message)

    function hint() {
        return available ? Ui.text("On a device on the same network, use the password “%1” to open this address.",details.code) +
            "\n\n"+details.url : strings.sharingFailed;
    }
    function open() {
        if (available) { credentials(hint()); return; }
        details=null;
        busy=true;
        minimum.start();
        requested=true;
        backend.share(true,false);
    }
    function finish() {
        if (!busy || minimum.running || !details) return;
        busy=false;
        credentials(hint());
    }
    function close() {
        minimum.stop();
        if (requested && backend) backend.share(false,false);
        requested=false;
        busy=false;
        details=null;
    }
    onPhotoRequestedChanged: if (photoRequested) {
        if (available) photoHint(hint());
        else { requested=true; backend.share(true,false); }
    }
    Component.onDestruction:close()
    Timer { id:minimum; interval:500; onTriggered:share.finish() }
    Timer {
        interval:share.watchingKey ? 1500 : 10000
        repeat:true; running:share.available
        onTriggered:share.backend.share(true,true)
    }
    Connections {
        target:share.backend
        ignoreUnknownSignals:true
        onShared: {
            if (!share.requested || !enabled) return;
            share.details=details;
            if (share.photoRequested) share.photoHint(share.hint());
            else share.finish();
        }
    }
}
