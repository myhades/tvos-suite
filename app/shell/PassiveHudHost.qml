import QtQuick 2.9
import "../audio"
import "../notifications"
import "../ui"

// Visual children attach directly to their destination so their z order with
// camera PiP and the control center survives a switch between windows.
Item {
    id: host
    property Item localSurface
    property Item centerSurface
    property Item floatingSurface
    property Item localScene
    property Item volumeScene
    property bool backdropPending: false
    property Item sampledScene
    property var cameraHost
    readonly property bool canExpand: notice.canExpand
    readonly property bool expanded: notice.expanded
    readonly property string fullScreenCameraId: notice.fullScreenCameraId
    property string outputGlyph
    readonly property bool volumeVisible: volume.drawing
    readonly property bool showing: notice.showing
    function toggleCamera() { return notice.toggleCamera(); }
    function cameraKey(key, okay, repeat) { notice.cameraKey(key, okay, repeat); }
    property Item cameraFeed
    property url cameraPlayer
    property string buttonHint: "LG Magic Remote"
    readonly property string noticeId: notice.visibleId
    function renewDoorbell(event) { notice.renewDoorbell(event.id, event.duration); }
    function dismissNotice() { return notice.dismiss(); }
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
        notice.present("doorbell", event.name, event.thumbnail, event.stream, event.id, "", event.duration || 30, fromHomeAssistant, event.cameraId);
    }
    function presentNotice(kind, label, picture) { notice.present(kind, label, picture); }
    function presentCompanion(event, demo) {
        notice.present("companion", event.content, "", "", event.id || (demo ? "" : String(Date.now())), event.icon, event.duration, !demo, "", event.title, event.multiline);
    }

    VolumeIndicator {
        id: volume
        outputGlyph: host.outputGlyph
        parent: host.hudSurface
        // The narrow HUD can sample its local scene directly. External
        // windows still use the live feed, never their own composite.
        sceneSource: host.centerSurface || host.away ? host.sampledScene : host.volumeScene
        anchors.fill: parent
        z: 105
    }
    NotificationHost {
        id: notice
        cameraHost: host.cameraHost
        buttonHint: host.buttonHint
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
