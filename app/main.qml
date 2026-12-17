import QtQuick 2.9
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
    readonly property string overlayRequest: parsed(launchParams).activateType || ''
    readonly property bool overlayOnly: overlayRequest === 'shellCenter' || overlayRequest === 'shellSaver' ||
                                        overlayRequest === 'shellWarm'
    visible: !overlayOnly
    color: 'black'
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
    // Another app came over tvos-suite: the next Home press returns to the app that was focused (Home.relaunch).
    property int activationGeneration: 0
    function confirmHomeActive(callback) {
        // Dismissing a floating sibling can give this Qt window focus while
        // another application's CARD is still on screen.
        var ticket = ++activationGeneration;
        lunaClient.call('luna://com.webos.surfacemanager/getForegroundAppInfo', {}, function(reply) {
            if (ticket !== activationGeneration || !win.active || handoffWindow.engaged || !reply || !reply.returnValue) return;
            if ((reply.foregroundAppInfo || []).some(function(w) {
                return !w.displayId && w.primary && w.appId === win.appId && w.windowType === '_WEBOS_WINDOW_TYPE_CARD';
            })) callback();
        });
    }
    onActiveChanged: if (ready && !handoffWindow.engaged) {
        if (active) {
            if (home.waitingForReturnFrame) win.update();
            confirmHomeActive(function() { home.becameActive(); });
        }
        else { activationGeneration++; home.away = true; }
    }
    property var launchParams: runner.launchParams || ({})
    onLaunchParamsChanged: if (ready) {
        if (parsed(launchParams).activateType === 'shellWarm') return;
        if (overlayOnly) {
            Qt.callLater(win.openRequestedOverlay);
            return;
        }
        if (handoffWindow.engaged) {
            // SAM can also reactivate our card with empty last-input parameters.
            // Only an explicit navigation request interrupts a handoff in progress.
            if (!parsed(launchParams).activateType) return;
            home.interruptLaunchCover();
        }
        var request = parsed(launchParams);
        if (!request.activateType && (home.away || home.returningFromHandoff))
            confirmHomeActive(function() { home.relaunch(request); });
        else { activationGeneration++; home.relaunch(request); }
        maybeBench(request);
    }
    property bool ready: false

    function openRequestedOverlay() {
        if (overlayRequest === 'shellSaver') shellControls.openSaverRequested();
        else if (overlayRequest === 'shellCenter') shellControls.openRequested();
    }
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
        onReleased: {
            home.recentCoverReleased();
            if (mapped) home.away = true;
            if (win.active) { home.forceActiveFocus(); if (!mapped) home.checkUnmappedLaunch(); }
        }
    }

    // Test mode ({"bench": 1}): walk the Dock (150 ms a move) for 12 s, then show the frame rate.
    property var gaps: []
    property double last: 0
    property bool counting: false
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
        if (!counting) return;
        var now = Date.now();
        if (last > 0) gaps.push(now - last);
        last = now;
    }
    Timer {
        id: bench
        interval: 150
        repeat: true
        property int n: 0
        property int dir: 1
        onTriggered: {
            if (n === 0) { win.gaps = []; win.last = 0; win.counting = true; }
            n++;
            if (home.selected + dir < 0 || home.selected + dir > 5) dir = -dir;
            home.keyDown(dir > 0 ? Qt.Key_Right : Qt.Key_Left, false);
            if (n < 80) return;
            stop();
            win.counting = false;
            var g = win.gaps.slice().sort(function (a, b) { return a - b; });
            var total = g.reduce(function (a, b) { return a + b; }, 0);
            benchText.text = (stage.render4k ? 'app 4K' : 'app 1080p') + ', ' + (home.art4k ? 'art 4K' : 'art 1080p') + ':  fps ' + (1000 * g.length / total).toFixed(1) + '  p50 ' + g[Math.floor(g.length / 2)] + ' ms  p95 ' +
                g[Math.floor(g.length * 0.95)] + ' ms  max ' + g[g.length - 1] + ' ms  (' + g.length + ' frames)';
        }
    }
    function maybeBench(p) {
        if (!p || !p.bench) return;
        // Test only: {"render": "4k"} draws everything at 3840x2160 off-screen and scales it down to the 1920x1080
        // graphics plane (the TV's compositor size); {"art": "4k"} decodes backdrops at 3840x2160.
        stage.render4k = p.render === '4k';
        home.art4k = p.art === '4k';
        bench.n = 0;
        benchText.text = 'measuring\u2026';
        bench.start();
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
        property bool render4k: false
        layer.enabled: render4k
        layer.textureSize: Qt.size(3840, 2160)
        layer.smooth: true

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
            win.ready = true; win.maybeBench(win.parsed(win.launchParams));
            if (win.overlayOnly) Qt.callLater(win.openRequestedOverlay);
        }
    }
    }
    UiText {
        id: benchText
        x: 60; y: 40
        visible: text !== ''
        color: 'white'
        style: Text.Outline
        styleColor: 'black'
        font.pixelSize: 36
    }
}
