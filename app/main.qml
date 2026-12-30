import QtQuick 2.9
import "home"
import "ui"
import "data/Catalog.js" as Catalog
import "setup/greeting/SetupMark.js" as Mark
import "platform/webos"
import Eos.Window 0.1

/* tvos-suite on the TV: run by LG's qml-runner, which sets `appId` and `params` (the launch parameters) for this
   file. The window is a normal app card; luna calls go through LG's QML Service. */
WebOSWindow {
    id: win
    width: 1920
    height: 1080
    readonly property bool overlayOnly: !settingUp && coordinator.overlayOnly
    visible: !overlayOnly
    color: 'transparent'
    Rectangle {
        anchors.fill: parent; color: 'black'; z: -1
        visible: !(win.settingUp && assistant.item && assistant.item.showingVideo)
    }
    appId: runner.id || 'io.github.myhades.tvossuite'
    windowType: '_WEBOS_WINDOW_TYPE_CARD'

    // qml-runner updates params on each SAM relaunch.
    Runner { id: runner }
    // tvos-suite handles Back itself (Settings pages, the grid, the shelf). Without this LG treats Back as "leave the
    // app" and offers to exit it, as for any app that doesn't take the key (StarfishAccessControlPolicy).
    // Set at runtime (declaring windowProperties in place stopped the window loading), and never fatal.
    property string backPolicy: ''
    function readSetupState() {
        // A normal boot can read the durable marker before the receiver has started.
        var marker=new XMLHttpRequest();
        marker.onreadystatechange=function(){
            if (marker.readyState!==XMLHttpRequest.DONE) return;
            var saved=null;
            try { saved=JSON.parse(marker.responseText); } catch (e) {}
            if (saved && saved.complete===true) startInterface(saved);
            else resolveStartup();
        };
        marker.open("GET",Catalog.dataUrl("setup.json")); marker.send();
    }
    // Count the reset pause from the first black frame, not process startup.
    property bool resetPause: false
    property string resetProbe: ""
    Timer {
        id: resetDelay
        interval: Mark.restartBlackMs
        onTriggered: win.readSetupState()
    }
    // FirstLaunch and DeviceSetup share one uninterrupted white mark.
    property bool markElapsed: false
    Timer { id: markMinimum; onTriggered: win.markElapsed = true }
    Component.onCompleted: {
        // Optional on older packages and during recovery. The helper does
        // nothing on the second pass or when private storage isn't available.
        var helper = Qt.createComponent("platform/webos/Initialize.qml");
        if (helper.status === Component.Ready) {
            var init = helper.createObject(win);
            if (init && typeof init.prepareCache === "function") init.prepareCache();
            if (init) {
                artwork.cacheTiles = init.tileCache === true;
                init.destroy();
            }
        }
        var params = parsed(runner.launchParams);
        if (params.afterReset && /^[0-9a-f]{32}$/.test(params.coverProbe)) resetProbe = params.coverProbe;
        resetPause = params.afterReset === true && !resetProbe;
        if (!resetPause) readSetupState();
        try {
            var props = windowProperties || {};
            props['_WEBOS_ACCESS_POLICY_KEYS_BACK'] = 'true';
            windowProperties = props;
            backPolicy = 'set';
        } catch (e) { backPolicy = 'failed: ' + e; }
    }
    // Normal boot goes from checking to ready. First run owns input until
    // committing -> warming -> revealing have handed it off to Home.
    property string phase: "checking"
    readonly property bool ready: phase === "ready"
    onReadyChanged: if (ready) initialization.active=false
    // Derive both flags from the same phase. Reading ready here can briefly
    // enter setup on a direct checking -> ready transition in Qt 5.12.
    readonly property bool settingUp: phase !== "checking" && phase !== "ready"
    readonly property bool applying: settingUp && phase !== "assistant"
    readonly property bool interactive: active && (ready ? !!launcher.item && launcher.item.view.interactive :
        phase === "assistant" && !!assistant.item && assistant.item.interactive)
    onInteractiveChanged: if (interactive && !deploymentAcknowledged) win.update()
    property var launchParams: runner.launchParams || ({})
    OverlayCoordinator {
        id: coordinator
        card: win
        view: launcher.item ? launcher.item.view : null
        overlay: launcher.item ? launcher.item.overlay : null
        cover: launcher.item ? launcher.item.cover : null
        client: lunaClient
    }
    onActiveChanged: {
        if (!active && (phase === "assistant" || phase === "checking")) {
            markMinimum.stop();
            markElapsed = false;
        }
        if (ready) coordinator.activeChanged();
        else if (active && phase === "assistant") resolveStartup();
    }
    onLaunchParamsChanged: if (ready) coordinator.launchChanged()
    function parsed(p) {
        try { if (typeof p === 'string') p = JSON.parse(p || '{}'); } catch (e) { p = {}; }
        return p || {};
    }


    // On a fresh IPK, constructing Service before the role is registered
    // leaves that client unusable for the lifetime of the card.
    property var lunaClient: null
    Component { id: makeClient; LunaClient { applicationId:win.appId } }
    function startInterface(state) {
        if (!lunaClient) lunaClient=makeClient.createObject(win);
        setupState=state;
        if (state.complete) {
            phase="checking";
            var kind = parsed(launchParams).activateType;
            if (kind === "shellCenter" || kind === "shellSaver" || kind === "shellWarm") {
                launcher.load();
            } else {
                // Compile the scene on Qt's loader thread while the GUI thread
                // resolves artwork and registers the fonts used by Home.
                launcher.load(Qt.binding(function() { return artwork.index; }));
                artwork.prepare(parsed(launchParams));
                Style.prepareFonts();
                // Let the window present black and initialize its render
                // context while the loader is still compiling the scene.
                win.update();
                // Direct destinations need usable child loaders when they
                // dispatch their first command. Keep the artwork head start.
                if (kind && kind !== "home")
                    Qt.callLater(function() { launcher.asynchronous = false; });
            }
        } else phase="assistant";
    }
    property bool deploymentAcknowledged: false
    onFrameSwapped: {
        if (active && !markElapsed && !markMinimum.running &&
            ((assistant.item && assistant.opacity === 1) || (initialization.visible && initialization.item && !initialization.item.failed))) {
            if (resetProbe) {
                Mark.releaseCover(resetProbe, markMinimum);
                resetProbe = "";
            } else {
                markMinimum.interval = Mark.whiteMinimumMs();
                markMinimum.start();
            }
        }
        if (resetPause) {
            resetPause = false;
            resetDelay.start();
        }
        if (interactive && !deploymentAcknowledged) {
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
                    request.open("POST", Catalog.LOCAL_API+"/ui/presented");
                    request.setRequestHeader("Content-Type","application/json");
                    request.send("{}");
                });
            }
        }
        if (assistant.item && active && !assistant.item.loaded)
            Qt.callLater(function() { if (assistant.item && active) assistant.item.initialize(); });
        if (phase==="warming" && assistant.item && launcher.status===Loader.Ready && launcher.item.view.arrivalReady) {
            phase="revealing";
            assistant.item.revealHome();
        }
        if (launcher.item) launcher.item.presentFrame();
    }

    // Only one owner for input. The first-run path has no shell windows,
    // Home shortcuts, media sessions or screen saver running underneath it.
    property var setupState: ({})
    property int startupGeneration: 0
    function resolveStartup() {
        var generation=++startupGeneration;
        retry.stop();
        var req = new XMLHttpRequest();
        req.onreadystatechange=function() {
            if (req.readyState!==XMLHttpRequest.DONE || generation!==startupGeneration || applying || ready) return;
            var state=null;
            try { state=JSON.parse(req.responseText); } catch(e) {}
            if (!state || typeof state.complete!=="boolean") {
                if (phase==="assistant") return;
                initialization.active=true;
                if (initialization.item && !initialization.item.failed) retry.start();
                return;
            }
            startInterface(state);
        };
        req.open("GET",Catalog.LOCAL_API+"/ui/setup"); req.send();
    }
    Timer { id:retry; interval:500; onTriggered:win.resolveStartup() }
    Loader {
        id:initialization
        anchors.fill:parent
        active:false
        visible:win.phase==="checking" || (!!item && item.failed)
        focus:visible
        z:501
        source:"setup/FirstLaunch.qml"
        onLoaded:{
            function abort() {
                markMinimum.stop();
                win.markElapsed=false;
                ++startupGeneration;
                retry.stop();
                deadline.stop();
            }
            item.aborted.connect(abort);
            item.retry.connect(function(){
                initialization.active=false;
                win.phase="checking";
                win.deploymentAcknowledged=false;
                win.resolveStartup();
            });
            if (item.failed) abort();
            else deadline.start();
        }
        onActiveChanged:if (!active) deadline.stop()
        Timer {
            id:deadline; interval:60000
            onTriggered:if (win.phase==="checking" && initialization.item) initialization.item.fail()
        }
    }
    Loader {
        id:assistant; anchors.fill:parent; z:500
        active:win.applying || (win.settingUp && win.active) || (win.ready && opacity>0)
        focus:win.settingUp
        source:active ? "setup/DeviceSetup.qml" : ""
        opacity:win.settingUp ? 1 : 0
        Behavior on opacity {
            // The replacement mark must already be opaque at the first swap.
            enabled: win.resetProbe === ""
            NumberAnimation { duration:380; easing.type:Easing.InOutSine }
        }
        onLoaded:{
            item.luna=lunaClient;
            item.minimum=Qt.binding(function(){ return win.markElapsed; });
            item.appId=win.appId;
            item.initialState=Qt.binding(function(){ return win.setupState; });
            item.committingChanged.connect(function(){
                if (item && (win.phase==="assistant" || win.phase==="committing"))
                    win.phase=item.committing ? "committing" : "assistant";
            });
            item.prepareHome.connect(function(){ win.phase="warming"; launcher.load(); });
            item.finished.connect(function(){
                win.phase="ready";
                launcher.item.view.forceActiveFocus();
            });
            win.update();
        }
    }
    StartupArtwork { id: artwork }
    readonly property alias customIcons: artwork.customIcons
    Connections {
        target: launcher.item ? launcher.item.view : null
        onStagingGridChanged: if (!target.stagingGrid) artwork.release()
    }
    Loader {
        id:launcher
        active:false; focus:!win.settingUp
        // Let the GUI dispatch locale and inventory replies during incubation.
        // Hidden windows have no frame clock to drive asynchronous construction.
        asynchronous: win.settingUp || !win.overlayOnly
        onLoaded: if (!win.settingUp) {
            item.launchIndex = null;
            if (!item.view.stagingGrid) artwork.release();
            win.phase="ready";
            if (win.overlayOnly) Qt.callLater(coordinator.openRequestedOverlay);
        }
        anchors.fill:parent
        onStatusChanged: if (status===Loader.Error && assistant.item) {
            active=false;
            win.phase="assistant";
            if (assistant.item) assistant.item.failed();
        }
        function load(index) {
            setSource("Launcher.qml", {win: win, coordinator: coordinator, launchIndex: index || null});
            active = true;
        }
    }
}
