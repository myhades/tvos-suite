import QtQuick 2.9
import "../ui"
import "../controlcenter"

// Loaded by ControlCenterHost in the shared session so a panel import failure
// never prevents the card or initial setup from being constructed.
ControlCenter {
    id: centerView
    restrictionsEnabled: session.access.enforced
    onAccessibilityToggle: {
        session.setAccessibility(key, !Accessibility.options[key]);
        if (session.currentSettingsPage.indexOf("ax:")===0) session.refreshSettings();
    }
    priming: warmup.active || (session.externalCenter && session.shellWindow.waitingForFrame)
    device: session.deviceStatus
    media: session.media
    avatarOrigin: session.away ? Qt.rect(0,0,0,0) : session.centerAvatarOrigin
    cameraImage:session.cameraImage; cameraFeed:cameraInUse ? cameraFeedLoader : null; cameraName:session.cameraName
    snapshotTime: Number(session.cameraSnapshot.timestamp || 0)
    hasHomeCamera: session.hasHomeCamera
    cameraChoices: session.viewerCameras.length
    cameraHost: session
    cameraBackground: blocking && !session.externalCenter ? underlying : null
    cameraIndex: Math.max(0, session.viewerCameras.indexOf(session.companionCamera))
    companionScenes: session.companionScenes
    showHomeTab: session.companionHomeAvailable
    cameraSymbol: session.companionCamera ? session.companionCamera.symbol : ""
    canPinCamera: session.cameraPiPEnabled
    pinCorner: session.pinCorner
    cameraAccessories: session.companionCamera ? session.companionCamera.accessories : []
    onAccessoryRequested: function(accessoryId) {
        session.toggleCameraAccessory(session.companionCamera, accessoryId);
    }
    onCameraStep: session.cycleCompanionCamera(direction)
    runScene: function(id, done) { companion.runScene(id, done); }
    onCameraOpened:session.cameraPinned=false
    onPinRequested: {
        if (session.cameraPiPEnabled) { session.pinnedStill=still; session.cameraPinned=true; }
        controlCenter.dismiss();
    }
    onMediaToggleRequested: mediaSession.toggleMediaPlayback()
    onMediaAppRequested: {
        if (session.access.lockedApp(id)) { controlCenter.selectDestination("lockedApp:"+id); return; }
        controlCenter.dismiss();
        session.launch(session.appById[id] || { id:id, name:session.media.name || id });
    }
    endTimeText: device.deadline ? session.formatClock(new Date(device.deadline)) : ''
    onPowerRequested: {
        controlCenter.powerPending = true;
        controlCenter.dismiss();
    }
    onDestinationRequested: controlCenter.selectDestination(destination)
    scene: !blocking && !priming ? null :
           session.externalCenter ? session.shellWindow.liveScene : localOverlay.item
    sampledBackground: true
    doNotDisturb: !!session.prefs.doNotDisturb
    onQuietRequested: session.setPref('doNotDisturb',!session.prefs.doNotDisturb)
    clockText: clock.text; initial: session.initial
    profiles:session.profiles
    activeProfile:session.activeProfile
    onProfileChosen:{
        if (index===session.profiles.length) controlCenter.selectDestination("addProfile");
        else { session.switchProfile(index,true); controlCenter.dismiss(); }
    }
    pointerEnabled: session.pointerEnabled
}
