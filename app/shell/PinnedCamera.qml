import QtQuick 2.9
import "../camera"

CameraPictureInPicture {
    buttonHint: session.prefs.buttonHint || "LG Magic Remote"
    pinned: session.cameraPinned
    parent: passive.hudSurface
    corner:session.pinCorner
    controlsVisible:session.pinControlsActive; pointerEnabled:session.pointerEnabled && !controlCenter.blocking
    readonly property int pinnedIndex: session.viewerCameras.map(function(camera) { return camera.id; }).indexOf(session.pinnedId)
    readonly property var device: pinnedIndex >= 0 ? session.viewerCameras[pinnedIndex] : null
    cameraName: device ? device.title : session.cameraName
    videoFeed: device ? session.cameraFeedAt(pinnedIndex) : cameraFeedLoader
    cameraSymbol: device ? device.symbol : ""
    visible: session.cameraPinned && (!session.centerCameraExpanded || session.pinReturnOrigin.width > 0); z: 101
    readonly property var still: session.pinnedStill || (device && (device.preview ? device.snapshot : session.cameraSnapshots[device.id]))
    imageSource: !visible ? "" : still ? still.url : device ? "" : session.cameraImage
    onControlsRequested: session.activatePinControls()
    onDismissControlsRequested: session.dismissPinControls()
    onCloseRequested: session.closeCameraPin()
    onClosed: session.cameraPinned=false
    onExpandRequested: session.openPinnedCamera()
    onCornerRequested: session.pinCorner=nextCorner
}
