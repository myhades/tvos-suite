import QtQuick 2.9
import "../notifications"

NotificationHost {
    cameraHost: host.cameraHost
    buttonHint: host.buttonHint
    doNotDisturb: host.doNotDisturb
    sharedFeed: host.cameraFeed
    cameraPlayer: host.cameraPlayer
    parent: host.hudSurface
    sceneSource: host.glassScene
    backdropPending: host.backdropPending
    slotReady: host.slotReady
    centerBusy: host.centerBusy
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.rightMargin: 51 - (sliding ? (1-reveal)*(width+51) : 0)
    anchors.topMargin: 50
    z: profile ? 5100 : 110
}
