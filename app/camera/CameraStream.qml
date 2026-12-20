import QtQuick 2.9
import "CameraSource.js" as CameraSource

// A stream owns its decoder for exactly as long as a visible consumer needs it.
// Recreate on an endpoint change so a late frame from the old camera cannot win.
Item {
    id: feed
    property var endpoint: ""
    readonly property var description: CameraSource.describe(endpoint)
    property url nativePlayer
    property bool requested: false
    property bool requirePresentedFrame: false
    property string snapshotId
    signal snapshotReady(string id, var snapshot)
    readonly property bool active: requested && description.url !== ""
    readonly property Item item: player.item
    readonly property Item texture: item && item.frameTexture ? item.frameTexture : nativeTexture
    visible: false
    function configure() {
        if (player.cameraId && player.item && typeof player.item.lastSnapshot === "function") {
            var snapshot = player.item.lastSnapshot();
            if (snapshot) feed.snapshotReady(player.cameraId, snapshot);
        }
        player.source = "";
        Qt.callLater(openStream);
    }
    function openStream() {
        if (!active) return;
        var component;
        if (description.transport === "jpeg-websocket" && /^wss?:/i.test(description.url))
            component = Qt.resolvedUrl("CameraPlayerSocket.qml");
        else if (description.transport === "local-jpeg" && /^http:\/\/127\.0\.0\.1:\d+\/ui\/live\//.test(description.url))
            component = Qt.resolvedUrl("CameraPlayerJpeg.qml");
        else if (description.transport === "native" && !/^wss?:/i.test(description.url))
            component = nativePlayer;
        else return;
        if (component.toString()) {
            player.cameraId = snapshotId;
            player.description = description;
            player.setSource(component);
        }
    }
    Loader {
        id: player
        anchors.fill: parent
        property string cameraId
        property var description: null
        onLoaded: {
            if (feed.requirePresentedFrame && item.presentedFrame === undefined) {
                source = "";
                return;
            }
            if (feed.description.transport === "jpeg-websocket") item.subscribe = feed.description.subscribe;
            item.source = feed.description.url;
        }
    }
    ShaderEffectSource {
        id: nativeTexture
        anchors.fill: parent
        hideSource: true
        smooth: true
        sourceItem: feed.item && !feed.item.frameTexture ? feed.item : null
    }
    onActiveChanged: configure()
    onDescriptionChanged: if (!player.item || !CameraSource.same(description, player.description)) configure()
    onNativePlayerChanged: configure()
    onSnapshotIdChanged: configure()
}
