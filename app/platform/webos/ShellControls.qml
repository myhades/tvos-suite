import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import Eos.Window 0.1
import "../../shell"

// The shell publishes one short-lived command at a time. FolderListModel uses
// filesystem notifications; the GUI can stay resident behind another card.
WebOSWindow {
    id: overlay
    property var home
    signal returnRequested(string owner, string image)
    property string lastReturnToken: ""
    property string lastToken: ''
    property string saverToken: ''
    property bool saverMounted: false
    property bool pinMounted: false
    property string lastCameraToken: ''
    property url saverSnapshot
    readonly property alias saverSurface: saverItem
    readonly property bool centerVisible: visible && !saverMounted && !pinMounted
    readonly property bool waitingForFrame: session.waitingForFrame
    readonly property alias controls: controlsItem
    readonly property bool samplePending: centerVisible && sampler.pending
    readonly property Item liveScene: centerVisible ? sampler.scene : null
    width: 1920; height: 1080
    visible: false
    color: 'transparent'
    windowType: '_WEBOS_WINDOW_TYPE_OVERLAY'
    Component.onCompleted: {
        var props = windowProperties || {};
        props['_WEBOS_ACCESS_POLICY_KEYS_BACK'] = 'true';
        windowProperties = props;
    }
    FolderListModel {
        id: commands
        folder: 'file:///tmp/tvos-suite-app-frames/commands'
        nameFilters: ['*.return', '*.notice-key', '*.center', '*.camera-key', '*.saver', '*.wake', '*.native-saver', '*.native-saver-time']
        showDirs: false
        onCountChanged: Qt.callLater(overlay.deliver)
        onStatusChanged: if (status === FolderListModel.Ready) Qt.callLater(overlay.deliver)
    }
    function hasCommand(token) {
        for (var i=0; i<commands.count; i++)
            if (commands.get(i,'fileName') === token) return true;
        return false;
    }
    property string lastNoticeKey: ""
    readonly property var noticeKeys: ({home:Qt.Key_Home, back:Qt.Key_Back, ok:Qt.Key_Return,
                                       left:Qt.Key_Left, right:Qt.Key_Right, up:Qt.Key_Up, down:Qt.Key_Down})
    function deliver() {
        if (!home) return;
        home.nativeSaverActive = hasCommand('active.native-saver');
        for (var i = 0; i < commands.count; ++i) {
            var press = /^([a-f0-9]+)\.(\d+)\.(\w+)\.notice-key$/.exec(commands.get(i,'fileName'));
            if (press && press[2] > lastNoticeKey && noticeKeys[press[3]]) {
                lastNoticeKey = press[2];
                if (Date.now() - Number(press[2])/1000000 < 2000)
                    home.noticeKey(press[1], noticeKeys[press[3]], false);
            }
            var token = commands.get(i,'fileName');
            if (!home.nativeSaverActive && token !== lastReturnToken && /^[0-9]+\.return$/.test(token)) {
                var shot = home.frameRecord('return');
                if (shot.token === token && shot.expires >= Date.now()) {
                    lastReturnToken = token;
                    returnRequested(shot.app, shot.image || '');
                }
            }
            var timer = /^(\d+)\.native-saver-time$/.exec(commands.get(i,'fileName'));
            if (timer) home.nativeSaverMinutes = Number(timer[1]);
        }
        if (home.nativeSaverActive) {
            var ignored = home.frameRecord('saver');
            if (ignored.token) saverToken = ignored.token;
            return;
        }
        if (!commands.count) return;
        var cameraAction = home.frameRecord('camera-key');
        if (cameraAction.token && cameraAction.token !== lastCameraToken &&
            cameraAction.expires >= Date.now() && hasCommand(cameraAction.token)) {
            lastCameraToken = cameraAction.token;
            home.dispatchCameraRemote(cameraAction.action, cameraAction.origin || '');
            return;
        }
        if (saverMounted && saverToken && hasCommand(saverToken + '.wake')) {
            home.wakeScreenSaver();
            return;
        }
        deliverSaver(false);
        var record = home.frameRecord('center');
        if (!record.token || record.token === lastToken || !(record.expires >= Date.now())) return;
        if (!hasCommand(record.token)) return;
        lastToken = record.token;
        if (saverMounted) { home.wakeScreenSaver(); return; }
        if (visible) {
            if (pinMounted) { home.pinControlsActive = false; present(); }
            else if (waitingForFrame) hide();
            else home.toggleControlCenter();
            return;
        }
        if (record.app === home.appId) { home.toggleControlCenter(); return; }
        present();
    }
    function openRequested() {
        if (!home || visible) return;
        var record = home.frameRecord('center');
        if (!record.token || record.token === lastToken || !(record.expires >= Date.now())) return;
        lastToken = record.token;
        present();
    }
    function openSaverRequested() { deliverSaver(true); }
    function deliverSaver(fromLaunch) {
        if (!home || visible || home.nativeSaverActive) return;
        var record = home.frameRecord('saver');
        if (!record.token || record.token === saverToken || record.expires < Date.now()) return;
        if (!fromLaunch && !hasCommand(record.token)) return;
        saverToken = record.token;
        // Verify the requested owner still has the primary card before mapping above it.
        home.call('luna://com.webos.surfacemanager/getForegroundAppInfo', {}, function(reply) {
            if (overlay.visible || home.nativeSaverActive || saverToken !== record.token || !reply || !reply.returnValue) return;
            var windows = reply.foregroundAppInfo || [];
            if (windows.some(function(window) { return !window.displayId &&
                    (window.windowType === '_WEBOS_WINDOW_TYPE_SCREENSAVER' || window.appId === 'com.webos.app.screensaver'); })) return;
            var foreground = windows.some(function(window) {
                return !window.displayId && window.primary && window.appId === record.app &&
                       window.windowType === '_WEBOS_WINDOW_TYPE_CARD';
            });
            if (foreground) {
                if (record.app === home.appId) {
                    if (home.screenSaver.canIdle) home.tryScreenSaver('', record.mediaPlaying);
                    return;
                }
                var canUseImage = record.image === record.app + '-0.jpg' || record.image === record.app + '-1.jpg';
                saverSnapshot = canUseImage ? 'file:///tmp/tvos-suite-app-frames/' + record.image : '';
                home.away = true;
                if (!home.tryScreenSaver('', record.mediaPlaying)) saverSnapshot = '';
            }
        });
    }
    function mountSaver() {
        saverMounted = true;
        show();
        controlsItem.forceActiveFocus();
    }
    function unmountSaver() {
        if (saverMounted) hide();
    }
    function present() {
        pinMounted = false;
        session.present(false);
    }
    function mountPinControls() {
        if (centerVisible) session.close();
        pinMounted = true;
        show();
        controlsItem.forceActiveFocus();
    }
    function unmountPinControls() { if (pinMounted) hide(); }
    ExternalCenterSession {
        id: session
        onMount: {
            overlay.show();
        }
        onPrepare: {
            overlay.home.prepareExternalCenter();
            controlsItem.forceActiveFocus();
        }
        onReveal: {
            firstFrameDeadline.stop();
            overlay.home.showExternalCenter();
        }
        onDiscard: if (overlay.home) overlay.home.discardPreparedCenter()
    }
    Timer {
        id: firstFrameDeadline
        interval: 1000
        onTriggered: {
            // Late sessions reconstruct from paired frames while controls are visible.
            session.frameReady();
        }
    }
    Connections {
        target: commands
        onRowsInserted: Qt.callLater(overlay.deliver)
        onRowsRemoved: Qt.callLater(overlay.deliver)
        onDataChanged: Qt.callLater(overlay.deliver)
    }
    onCenterVisibleChanged: {
        if (centerVisible) firstFrameDeadline.start();
        else firstFrameDeadline.stop();
    }
    onVisibleChanged: {
        if (!visible) {
            if (pinMounted && home) home.pinControlsActive = false;
            pinMounted = false;
            if (saverMounted) {
                saverMounted = false;
                saverSnapshot = '';
                if (home && home.screenSaver.external) home.screenSaver.finish();
            }

            firstFrameDeadline.stop();
            session.close();
            sampler.stop();
        }
    }
    Item {
        id: controlsItem
        anchors.fill: parent
        focus: true
        Keys.onPressed: {
            if (overlay.home.noticeKey("",event.key,event.isAutoRepeat)) {
                event.accepted = true;
                return;
            }
            if (overlay.saverMounted) {
                if (!event.isAutoRepeat) overlay.home.wakeScreenSaver();
            } else if (overlay.pinMounted) {
                overlay.home.externalCenterKey(event.key,event.isAutoRepeat);
            } else if (overlay.waitingForFrame) {
                if (overlay.home.isBack(event.key) && !event.isAutoRepeat) overlay.hide();
            } else {
                sampler.prioritizeInput();
                overlay.home.externalCenterKey(event.key,event.isAutoRepeat);
            }
            event.accepted=true;
        }
        Keys.onReleased: {
            if (overlay.home.doorbellExpanded) { event.accepted=true; return; }
            if (overlay.pinMounted) overlay.home.externalCenterKey(event.key,event.isAutoRepeat,true);
            else if (!overlay.saverMounted && !overlay.waitingForFrame && overlay.home.isOk(event.key) && !event.isAutoRepeat) {
                sampler.prioritizeInput();
                overlay.home.externalCenterKey(event.key,false,true);
            }
            event.accepted=true;
        }
    }
    Item {
        id: saverItem
        anchors.fill: parent
        z: 1
    }
    MouseArea {
        anchors.fill: parent
        z: 2
        visible: overlay.saverMounted
        acceptedButtons: Qt.AllButtons
        onPressed: overlay.home.wakeScreenSaver()
        onWheel: overlay.home.wakeScreenSaver()
    }
    SampledOverlay {
        id: sampler
        hostWindow: overlay
        role: "panel"; sampling: overlay.centerVisible
        onInitialFrameReady: session.frameReady()
        anchors.fill: parent
        controls: controlsItem
        waitingForFrame: overlay.waitingForFrame
        fullFrame: !!overlay.home && (overlay.home.centerCameraExpanded || overlay.home.doorbellExpanded)
    }
}
