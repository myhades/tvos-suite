import QtQuick 2.9
import "screensaver/snoopy"
import "home"
import "ui"
import "platform/webos"
import "screensaver"
import Eos.Window 0.1
import WebOS.Global 1.0

/* tvos-suite on the TV: run by LG's qml-runner, which sets `appId` and `params` (the launch parameters) for this
   file. The window is a normal app card; luna calls go through LG's QML Service. */
WebOSWindow {
    id: win
    width: 1920
    height: 1080
    readonly property bool overlayOnly: coordinator.overlayOnly
    visible: !overlayOnly
    color: 'transparent'
    Rectangle { anchors.fill: parent; color: 'black'; z: -1 }
    appId: runner.id || 'com.myhades.tvossuite'
    windowType: '_WEBOS_WINDOW_TYPE_CARD'

    // qml-runner updates params on each SAM relaunch.
    Runner { id: runner }
    // tvos-suite handles Back itself (Settings pages, the grid, the shelf). Without this LG treats Back as "leave the
    // app" and offers to exit it, as for any app that doesn't take the key (StarfishAccessControlPolicy).
    // Set at runtime (declaring windowProperties in place stopped the window loading), and never fatal.
    property string backPolicy: ''
    Component.onCompleted: {
        try {
            var props = windowProperties || {};
            props['_WEBOS_ACCESS_POLICY_KEYS_BACK'] = 'true';
            windowProperties = props;
            backPolicy = 'set';
        } catch (e) { backPolicy = 'failed: ' + e; }
    }
    property bool ready: false
    property var launchParams: runner.launchParams || ({})
    OverlayCoordinator {
        id: coordinator
        card: win
        view: home
        overlay: shellControls
        cover: handoffWindow
        client: lunaClient
    }
    onActiveChanged: if (ready) coordinator.activeChanged()
    onLaunchParamsChanged: if (ready) coordinator.launchChanged()
    function parsed(p) {
        try { if (typeof p === 'string') p = JSON.parse(p || '{}'); } catch (e) { p = {}; }
        return p || {};
    }


    LunaClient { id: lunaClient; applicationId: win.appId }
    SnoopyLibrary { id: snoopyLibrary }
    readonly property alias launcherView: home
    ShellControls {
        id: shellControls; appId: win.appId; home: win.launcherView
        onReturnRequested: {
            if (win.ready && !handoffWindow.engaged && !win.active)
                handoffWindow.holdReturn(home.prepareReturn(owner, image));
        }
    }
    WebOSWindow {
        id: passiveHud
        appId: win.appId; width:1920; height:1080; color:"transparent"
        windowType: "_WEBOS_WINDOW_TYPE_FLOATING"
        flags: Qt.Window | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        visible: win.ready && home.floatingHudVisible && !shellControls.pinMounted && !handoffWindow.engaged
        Item { id: passiveControls; anchors.fill: parent }
        Loader {
            id: passiveSampler; anchors.fill: parent
            active: passiveHud.visible && home.passiveGlassActive
            sourceComponent: SampledOverlay {
                role: "hud"
                fullFrame: home.doorbellExpanded
                hostWindow: passiveHud; controls: passiveControls
            }
        }
    }
    WebOSWindow {
        id: companionWindow
        appId: win.appId; width:1920; height:1080; color:"transparent"
        windowType: "_WEBOS_WINDOW_TYPE_OVERLAY"
        visible: win.ready && home.away && home.companionPairingActive && !shellControls.centerVisible && !handoffWindow.engaged
        onVisibleChanged: if (visible) {
            var props = windowProperties || {};
            props['_WEBOS_ACCESS_POLICY_KEYS_BACK'] = 'true';
            windowProperties = props;
        }
        Item { id: companionModal; anchors.fill: parent }
    }
    VolumeMonitor {
        id: volumeMonitor
        replacing: home.prefs.replaceVolumeSlider === true
        fallbackRoute: home.deviceStatus.activeOutput
        applicationId: win.appId
        onChanged: home.displayVolume(value,direction,receiver,muted,pending)
        onUpdateLevel: home.updateVolume(value,muted)
    }
    LaunchCover {
        id: handoffWindow
        appId: win.appId
        client: lunaClient
        onReleased: coordinator.released(mapped)
    }

    property bool deploymentAcknowledged: false
    onFrameSwapped: {
        if (ready && active && !deploymentAcknowledged) {
            deploymentAcknowledged = true;
            var probe = parsed(launchParams).suiteProbe;
            if (typeof probe === "string" && /^[0-9a-f]{32}$/.test(probe)) {
                Qt.callLater(function() {
                    var request = new XMLHttpRequest();
                    request.open("GET", "http://127.0.0.1:47992/presented/" + probe);
                    request.send();
                });
            } else {
                Qt.callLater(function() {
                    var request = new XMLHttpRequest();
                    request.open("POST", home.companionAddress + "/ui/presented");
                    request.setRequestHeader("Content-Type","application/json");
                    request.send("{}");
                });
            }
        }
        if (ready && win.active && home.waitingForReturnFrame && !handoffWindow.engaged) {
            if (handoffWindow.holdingReturn) handoffWindow.dropReturn();
            home.returnFramePresented();
        }
    }

    // Keep an app frame on the ordinary card while the floating window draws
    // the live stage. The compositor may reuse the card's last buffer on Home.
    Rectangle {
        anchors.fill: parent
        visible: handoffWindow.engaged
        color: 'black'
        Image {
            anchors.fill: parent
            source: handoffWindow.engaged ? home.handoffFrame : ''
            cache: false
            fillMode: Image.PreserveAspectCrop
        }
    }
    Item {
        id: stage
        parent: handoffWindow.engaged ? handoffWindow.contentItem : win.contentItem
        width: 1920
        height: 1080
    Home {
        id: home
        volumeRoute: volumeMonitor.route
        snoopySource: snoopyLibrary
        companionAddress: "http://127.0.0.1:47991"
        companionModalSurface: away && !shellWindow.centerVisible ? companionModal : shellWindow.centerVisible ? shellWindow.controls : null
        shellWindow: shellControls
        floatingHudHost: shellControls.pinMounted ? shellControls.controls : passiveControls
        floatingHudPending: !passiveSampler.item || passiveSampler.item.pending
        floatingHudScene: passiveSampler.item ? passiveSampler.item.scene : null
        launchCover: handoffWindow
        luna: lunaClient
        appId: win.appId
        launchParams: win.parsed(win.launchParams)
        backKeys: [WebOS.Key_webOS_Back]
        focus: true
        Component.onCompleted: {
            if (win.overlayOnly) home.away = true;
            else forceActiveFocus();
            win.ready = true;
            if (win.overlayOnly) Qt.callLater(coordinator.openRequestedOverlay);
        }
    }
    }
}
