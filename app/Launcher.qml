import QtQuick 2.9
import "shell"
import "data/Catalog.js" as Catalog
import "platform/webos"
import Eos.Window 0.1
import WebOS.Global 1.0

// Kept behind a URL boundary so startup can request artwork before Qt
// compiles the shared session. Setup doesn't construct the shell until Welcome.
Item {
    id: runtime
    property var win
    property var coordinator
    property var launchIndex

    Loader {
        id: snoopyLibrary
        asynchronous: !home.coveredStartup && runtime.coordinator.overlayRequest !== "shellSaver"
        active: home.preload || !asynchronous
        source: "screensaver/snoopy/SnoopyLibrary.qml"
    }
    readonly property alias view: home
    // Overlay windows are optional. A missing window extension or
    // sampling module must leave the ordinary Home card functional.
    Loader {
        id: shellLoader
        Component.onCompleted: setSource("platform/webos/ShellControls.qml",
            {appId:runtime.win.appId, home:runtime.view})
    }
    Connections {
        target: shellLoader.item
        onReturnRequested: {
            if (runtime.win.ready && !handoffWindow.engaged && !runtime.win.active)
                handoffWindow.holdReturn(home.prepareReturn(owner, image));
        }
    }
    WebOSWindow {
        id: passiveHud
        appId: runtime.win.appId; width:1920; height:1080; color:"transparent"
        windowType: "_WEBOS_WINDOW_TYPE_FLOATING"
        flags: Qt.Window | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        visible: runtime.win.ready && home.floatingHudVisible && !(runtime.overlay && runtime.overlay.pinMounted) && !handoffWindow.engaged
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
        appId: runtime.win.appId; width:1920; height:1080; color:"transparent"
        windowType: "_WEBOS_WINDOW_TYPE_OVERLAY"
        visible: runtime.win.ready && home.away && home.companionPairingActive && !home.externalCenter && !handoffWindow.engaged
        onVisibleChanged: if (visible) {
            var props = windowProperties || {};
            props['_WEBOS_ACCESS_POLICY_KEYS_BACK'] = 'true';
            windowProperties = props;
        }
        Item { id: companionModal; anchors.fill: parent }
    }
    VolumeMonitor {
        id: volumeMonitor
        replacing: home.remoteAvailable && home.prefs.replaceVolumeSlider !== false
        fallbackRoute: home.deviceStatus.activeOutput
        applicationId: runtime.win.appId
        onChanged: home.displayVolume(value,direction,receiver,muted,pending)
        onUpdateLevel: home.updateVolume(value,muted)
    }
    LaunchCover {
        id: handoffWindow
        appId: runtime.win.appId
        client: runtime.win.lunaClient
        onReleased: runtime.coordinator.released(mapped)
    }

    // Keep an app frame on the ordinary card while the floating window draws
    // the live stage. The compositor may reuse the card's last buffer on Home.
    Rectangle {
        anchors.fill: parent
        visible: handoffWindow.engaged
        color: 'black'
        Image {
            anchors.fill: parent
            cache: home.shareLaunchImage
            source: handoffWindow.engaged ? home.handoffFrame : ''
            fillMode: Image.PreserveAspectCrop
        }
    }
    Item {
        id: stage
        parent: handoffWindow.engaged ? handoffWindow.contentItem : runtime.win.contentItem
        width: 1920
        height: 1080
        LauncherSession {
            id: home
            initialIndex: runtime.launchIndex
            customIcons: runtime.win.customIcons
            volumeRoute: volumeMonitor.route
            snoopySource: snoopyLibrary.item
            companionAddress: Catalog.LOCAL_API
            companionModalSurface: away && !externalCenter ? companionModal : externalCenter ? shellWindow.controls : null
            shellWindow: runtime.overlay
            floatingHudHost: shellWindow && shellWindow.pinMounted ? shellWindow.controls : passiveControls
            floatingHudPending: !passiveSampler.item || passiveSampler.item.pending
            floatingHudScene: passiveSampler.item ? passiveSampler.item.scene : null
            launchCover: handoffWindow
            luna: runtime.win.lunaClient
            tvLanguage: runtime.win.lunaClient.tvLanguage
            tvRegion: runtime.win.lunaClient.tvRegion
            tvTimeFormat: runtime.win.lunaClient.tvTimeFormat
            appId: runtime.win.appId
            launchParams: runtime.win.settingUp ? ({}) : runtime.win.parsed(runtime.win.launchParams)
            backKeys: [WebOS.Key_webOS_Back]
            holdArrival:runtime.win.settingUp
            focus: !runtime.win.settingUp
            Component.onCompleted: {
                if (runtime.win.overlayOnly) home.away = true;
                else if (!runtime.win.settingUp) forceActiveFocus();
            }
        }
    }
    readonly property alias overlay: shellLoader.item
    readonly property alias cover: handoffWindow
    function presentFrame() {
        if (runtime.win.ready && runtime.win.active && home.waitingForReturnFrame && !handoffWindow.engaged) {
            if (handoffWindow.holdingReturn) handoffWindow.dropReturn();
            home.returnFramePresented();
        }
    }

}
