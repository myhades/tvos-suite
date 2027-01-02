import QtQuick 2.9
import "../audio"
import "../ui"

// Visual children attach directly to their destination so their z order with
// camera PiP and the control center survives a switch between windows.
Item {
    id: host
    readonly property alias volumeMaterial: volume.barMaterial
    property Item localSurface
    property Item centerSurface
    property Item floatingSurface
    property Item volumeOverlay
    property Item localScene
    property bool backdropPending: false
    property Item sampledScene
    property var cameraHost
    readonly property bool canExpand: !centerBusy && !!notice && notice.canExpand
    readonly property bool expanded: !!notice && notice.expanded
    readonly property string fullScreenCameraId: notice ? notice.fullScreenCameraId : ""
    property string outputGlyph
    readonly property bool volumeVisible: volume.drawing
    readonly property bool showing: !centerBusy && !!notice && notice.showing
    function toggleCamera() { return canExpand && notice.toggleCamera(); }
    function cameraKey(key, okay, repeat) { if (notice) notice.cameraKey(key, okay, repeat); }
    property Item cameraFeed
    property url cameraPlayer
    property string buttonHint: "LG Magic Remote"
    readonly property bool sleepVisible: showing && notice.kind === "sleep"
    readonly property string noticeId: sleepVisible ? notice.eventId : notice ? notice.visibleId : ""
    function renewDoorbell(event) { if (notice) notice.renewDoorbell(event.id, event.duration); }
    function dismissNotice() { return !!notice && notice.dismiss(); }
    function sleepReminder(active) {
        if (active) {
            if (noticeLoader.ensure()) notice.present("sleep", "", null, null, Date.now().toString(16));
        } else if (notice) {
            if (notice.pending && notice.pending.kind === "sleep") {
                notice.pending = null;
                if (notice.phase === "waiting") notice.phase = "idle";
            }
            if (notice.kind === "sleep" && notice.showing) notice.leave();
        }
    }
    function cancelSleep() {
        if (!sleepVisible || !cameraHost.deviceStatus.endingSoon) return false;
        cameraHost.deviceStatus.setTimer(0);
        return true;
    }
    property bool away: false
    property bool cameraPinned: false
    property bool doNotDisturb: false
    property bool slotReady: true
    property bool centerBusy: false
    readonly property bool noticeActive: !!notice && notice.ownsSlot
    readonly property bool glassActive: noticeActive || volume.drawing
    // Both HUDs crop the original scene locally. Only other windows need the sampled feed.
    readonly property Item glassScene: centerSurface || away ? sampledScene : localScene
    readonly property bool floating: away && !centerSurface && !!floatingSurface
    readonly property Item hudSurface: centerSurface || (floating ? floatingSurface : localSurface)
    readonly property bool needsFloatingWindow: floating && (glassActive || cameraPinned)

    function displayVolume(value, delta, receiver, muted, pending) { volume.step(value, delta, receiver, muted, pending); }
    function updateVolume(value, muted) { volume.confirmLevel(value, muted); }
    function presentDoorbell(event, fromHomeAssistant) {
        if (noticeLoader.ensure()) notice.present("doorbell", event.name, event.thumbnail, event.stream, event.id, "", event.duration || 30, fromHomeAssistant, event.cameraId);
    }
    function presentNotice(kind, label, picture) { if (noticeLoader.ensure()) notice.present(kind, label, picture); }
    function presentCompanion(event, demo) {
        if (noticeLoader.ensure()) notice.present("companion", event.content, "", "", event.id || (demo ? "" : String(Date.now())), event.icon, event.duration, !demo, "", event.title);
    }

    VolumeIndicator {
        id: volume
        outputGlyph: host.outputGlyph
        parent: host.hudSurface
        sceneSource: host.glassScene
        overlaySource: host.volumeOverlay
        anchors.fill: parent
        z: 6100 // Above the picker, notices, Control Center and hover text.
    }
    readonly property bool preparing: noticeLoader.status === Loader.Loading
    readonly property Item notice: noticeLoader.item
    Loader {
        id: noticeLoader
        asynchronous: true
        active: host.cameraHost.preload || !asynchronous
        source: "HudNotice.qml"
        function ensure() {
            if (!item) asynchronous = false;
            return !!item;
        }
    }
}
