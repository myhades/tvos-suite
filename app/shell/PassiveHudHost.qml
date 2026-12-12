import QtQuick 2.9
import "../ui"

// Visual children attach directly to their destination so their z order with
// camera PiP and the control center survives a switch between windows.
Item {
    id: host
    property Item localSurface
    property Item centerSurface
    property Item floatingSurface
    property Item localScene
    property bool backdropPending: false
    property Item sampledScene
    property Item cameraFeed
    property url cameraPlayer
    property bool away: false
    property bool cameraPinned: false
    property bool doNotDisturb: false
    property bool slotReady: true
    readonly property bool noticeActive: notice.ownsSlot
    readonly property bool glassActive: noticeActive || volume.drawing
    readonly property Item glassScene: centerSurface || floating ? sampledScene : localScene
    readonly property bool floating: away && !centerSurface && !!floatingSurface
    readonly property Item hudSurface: centerSurface || (floating ? floatingSurface : localSurface)
    readonly property bool needsFloatingWindow: floating && (glassActive || cameraPinned)

    function displayVolume(value, delta, receiver, muted, pending) { volume.step(value, delta, receiver, muted, pending); }
    function updateVolume(value, muted) { volume.confirmLevel(value, muted); }
    function presentDoorbell(event, fromHomeAssistant) {
        notice.present("doorbell", event.name, event.thumbnail, event.stream, event.id, "", 0, fromHomeAssistant);
    }
    function presentNotice(kind, label, picture) { notice.present(kind, label, picture); }
    function presentCompanion(event) {
        notice.present("companion", event.content, "", "", "", event.icon, event.duration, true);
    }

    VolumeIndicator {
        id: volume
        parent: host.hudSurface
        sceneSource: host.glassScene
        anchors.fill: parent
        z: 105
    }
    NativeNotice {
        id: notice
        doNotDisturb: host.doNotDisturb
        sharedFeed: host.cameraFeed
        cameraPlayer: host.cameraPlayer
        parent: host.hudSurface
        sceneSource: host.glassScene
        backdropPending: host.backdropPending
        slotReady: host.slotReady
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 51
        anchors.topMargin: 50
        z: 110
    }
}
