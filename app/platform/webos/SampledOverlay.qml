import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import "../../design/materials/BackdropRegion.js" as Region
import "../../shell"
import "center" 1.0 as Live

Item {
    id: sampler
    property var hostWindow
    property Item controls
    property string role
    property bool sampling: true
    readonly property string token: sampling ? markers.currentToken : ""
    property bool waitingForFrame: false
    property bool fullFrame: false
    readonly property Item scene: feed.hasImage ? background : null
    property bool pending: true
    onSceneChanged: if (scene) { pending = false; firstSample.stop(); }
    // While the first pair is in flight, leave glass transparent. A missing
    // service or denied capture still leaves legible controls.
    Timer { id: firstSample; interval: 900; onTriggered: sampler.pending = false }
    signal initialFrameReady()
    anchors.fill: parent

    function prioritizeInput() { feed.prioritizeInput(); }
    function stop() { feed.stop(); }
    property bool complete: false
    onTokenChanged: if (complete) restart()
    onHostWindowChanged: if (complete) restart()
    Component.onCompleted: { complete = true; restart(); }
    property string connectedToken: ""
    function restart() {
        pending = true;
        firstSample.restart();
        if (!hostWindow || !token) {
            connectedToken = "";
            feed.stop();
        } else if (connectedToken !== token) {
            connectedToken = token;
            feed.start(hostWindow, token);
        }
    }

    // The shell publishes a new capability for each foreground card. An empty
    // list immediately retires its scene, including during display sleep.
    FolderListModel {
        id: markers
        folder: "file:///tmp/tvos-suite-app-frames/commands"
        property string currentToken: ""
        nameFilters: ["*.center." + sampler.role]; showDirs: false
        function syncToken() {
            var name = count ? get(count - 1, "fileName") : "";
            var suffix = "." + sampler.role;
            var stem = name.slice(0, -suffix.length);
            currentToken = name.slice(-suffix.length) === suffix && /^[0-9]+\.center$/.test(stem) ? stem : "";
        }
        onCountChanged: syncToken()
        onStatusChanged: if (status === FolderListModel.Ready) syncToken()
    }
    Connections {
        target: markers
        onRowsInserted: Qt.callLater(markers.syncToken)
        onRowsRemoved: Qt.callLater(markers.syncToken)
        onDataChanged: Qt.callLater(markers.syncToken)
    }

    Item {
        id: background
        visible: false; width: 1920; height: Region.field.height
        readonly property int fieldColumns: Region.columns
        Live.CenterFeed {
            id: feed; columns: background.fieldColumns; interval: Region.interval
            x: Region.field.x; width: Region.field.width; height: Region.field.height
            onPlanRequested: composition.prepare(ticket, grid, feed)
            onInitialFrameReady: sampler.initialFrameReady()
        }
    }
    OverlayComposition {
        id: composition
        anchors.fill: parent
        controls: sampler.controls
        waitingForFrame: sampler.waitingForFrame
        sparseHud: sampler.role === "hud"
        fullFrame: sampler.fullFrame
        pulse: feed.pulse
    }
}
