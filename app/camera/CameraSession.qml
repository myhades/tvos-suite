import QtQuick 2.9

Item {
    id: session
    property var host
    property var client
    property var center
    readonly property var companionCamera: host ? host.companionCamera : null
    readonly property var companionCameras: host ? host.companionCameras : []
    readonly property bool cameraInUse: !!center && center.cameraInUse
    function clear() { cameraSnapshots = ({}); offlineCameras = ({}); }
    onCompanionCamerasChanged: {
        var ids = companionCameras.map(function(camera) { return camera.id; });
        cameraSnapshots = retainCameras(cameraSnapshots, ids);
        offlineCameras = retainCameras(offlineCameras, ids);
    }
    function retainCameras(entries, ids) {
        var next = entries;
        Object.keys(entries).forEach(function(id) {
            if (ids.indexOf(id) >= 0) return;
            if (next === entries) next = Object.assign({}, entries);
            delete next[id];
        });
        return next;
    }
    onCameraInUseChanged: if (cameraInUse) {
        refreshCameraSnapshot();
        companionCameras.forEach(function(camera) {
            if (camera.id !== session.cameraSnapshotId) session.fetchCameraSnapshot(camera.id, false);
        });
    }
    Timer {
        interval: 30000
        repeat: true
        running: !!center && center.opened && center.page === "home" && center.hasHomeCamera &&
                 !(session.cameraFeedLoader && session.cameraFeedLoader.item && session.cameraFeedLoader.item.hasFrame)
        onTriggered: session.fetchCameraSnapshot(session.cameraSnapshotId, true)
    }
    readonly property string cameraSnapshotId: companionCamera && !companionCamera.preview ? companionCamera.id : ""
    property var cameraSnapshots: ({})
    property var offlineCameras: ({})
    function setCameraOffline(id, offline) {
        if (!id || !!offlineCameras[id] === offline) return;
        var flags = Object.assign({},offlineCameras);
        if (offline) flags[id]=true;
        else delete flags[id];
        offlineCameras=flags;
        if (!offline) return;
        var snapshots=Object.assign({},cameraSnapshots);
        delete snapshots[id];
        cameraSnapshots=snapshots;
        if (host.pinnedId===id) host.pinnedStill=null;
        client.cameraSnapshot(id,{clear:true});
    }
    readonly property var cameraSnapshot: companionCamera && companionCamera.preview ?
        companionCamera.snapshot : cameraSnapshots[cameraSnapshotId] || ({})
    onCameraSnapshotIdChanged: if (center && center.cameraInUse) refreshCameraSnapshot()
    function storeCameraSnapshot(id, result) {
        if (offlineCameras[id] || !result || !result.timestamp ||
            !companionCameras.some(function(camera) { return camera.id === id; })) return;
        var old = cameraSnapshots[id];
        if (old && old.timestamp >= result.timestamp) return;
        var updated = Object.assign({}, cameraSnapshots);
        updated[id] = result;
        cameraSnapshots = updated;
    }
    function fetchCameraSnapshot(id, refresh) {
        if (!id || offlineCameras[id]) return;
        client.cameraSnapshot(id, refresh ? {} : null, function(result) { session.storeCameraSnapshot(id, result); });
    }
    function refreshCameraSnapshot() {
        var id = cameraSnapshotId;
        if (!id || offlineCameras[id]) return;
        client.cameraSnapshot(id, null, function(result) {
            session.storeCameraSnapshot(id, result);
            if (result && !result.timestamp && id === session.cameraSnapshotId &&
                center && center.cameraInUse &&
                !(cameraFeedLoader && cameraFeedLoader.item && cameraFeedLoader.item.hasFrame)) session.fetchCameraSnapshot(id, true);
        });
    }
    // Both camera views consume the same decoder, including the handoff to PiP.
    readonly property Item cameraFeedLoader: host ? cameraFeedAt(Math.max(0, host.viewerCameras.indexOf(companionCamera))) : null
    function cameraFeedAt(index) {
        return index >= 0 && index < cameraFeeds.count ? cameraFeeds.itemAt(index) : null;
    }
    // Keep the selected decoder alive when its grid tile becomes the full-screen view.
    Repeater {
        id: cameraFeeds
        model: host ? Math.max(1, host.viewerCameras.length) : 0
        delegate: CameraStream {
            id: viewedFeed
            readonly property var device: host.viewerCameras[index] || null
            readonly property bool current: device ? !!host.companionCamera && device.id === host.companionCamera.id :
                                                    !host.companionCamera
            readonly property bool focused: current && !!center && center.page==="home" && center.row===0
            width: current && (host.centerCameraExpanded || host.doorbellExpanded || focused) ? 1920 : 568
            height: width*9/16
            readonly property bool reportedOffline: !!device && device.available===false
            readonly property bool offline: reportedOffline || (!!device && !!session.offlineCameras[device.id])
            readonly property bool live: !!item && item.hasFrame && !reportedOffline
            onLiveChanged: if (live && snapshotId) session.setCameraOffline(snapshotId,false)
            onDeviceChanged: if (device && device.available===false) session.setCameraOffline(device.id,true)
            // Allow the local JPEG bridge its full 15 s first-frame wait.
            Timer {
                interval: 16000
                running: viewedFeed.requested && !!viewedFeed.snapshotId && !viewedFeed.live && !viewedFeed.offline
                onTriggered: session.setCameraOffline(viewedFeed.snapshotId,true)
            }
            endpoint: reportedOffline ? "" : device ? device.stream : host.cameraStream
            requested: host.cameraPinned && !!device && device.id===host.pinnedId || !!center && center.cameraInUse &&
                       (current || center.gridActive)
            nativePlayer: host.cameraPlayer
            snapshotId: device && !device.preview ? device.id : ""
            onSnapshotReady: function(cameraId, snapshot) {
                if (session.offlineCameras[cameraId]) return;
                client.cameraSnapshot(cameraId, snapshot, function(result) { session.storeCameraSnapshot(cameraId, result); });
            }
        }
    }
}
