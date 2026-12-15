import QtQuick 2.9
import Eos.Window 0.1
import WebOSServices 1.0

WebOSWindow {
    id: cover
    property var client
    property bool engaged: false
    property bool targetMapped: false
    property bool querying: false
    property string targetId: ''
    property int generation: 0
    property int windowWatch: 0
    signal released(bool mapped)

    width: 1920; height: 1080
    // Only the still moves above the outgoing app. Keep the live stage
    // attached to the main card so it can render the first return frame.
    property bool holdingReturn: false
    visible: engaged || holdingReturn
    Image {
        id: still
        anchors.fill: parent
        visible: cover.holdingReturn
        cache: false
        fillMode: Image.PreserveAspectCrop
    }
    function holdReturn(url) {
        if (engaged || holdingReturn) return;
        still.source = url;
        holdingReturn = true;
        returnLimit.restart();
    }
    function dropReturn() {
        returnLimit.stop();
        holdingReturn = false;
        still.source = "";
    }
    Timer { id: returnLimit; interval: 1800; onTriggered: cover.dropReturn() }
    color: holdingReturn ? 'black' : 'transparent'
    windowType: '_WEBOS_WINDOW_TYPE_FLOATING'
    flags: Qt.Window | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput

    function begin(id) {
        dropReturn();
        generation++
        targetId = id
        targetMapped = querying = false
        engaged = true
        deadline.restart()
    }
    function finishAnimation() {
        if (!engaged || windowWatch) return
        // The initial reply supplies the current stack even if the app mapped during our animation.
        windowWatch = watcher.call('luna://com.webos.surfacemanager', '/getForegroundAppInfo', '{"subscribe":true}')
        if (!windowWatch) fallback.start()
    }
    function observe(reply) {
        if (!engaged || !reply || !reply.returnValue) return
        var stack = (reply.foregroundAppInfo || []).filter(function(w) { return !w.displayId })
        targetMapped = stack.some(function(w) {
            return w.primary && w.appId === targetId && w.windowType === '_WEBOS_WINDOW_TYPE_CARD'
        })
        if (targetMapped && !stack.some(function(w) { return w.windowType === '_WEBOS_WINDOW_TYPE_SPLASH' }))
            release()
    }
    Service {
        id: watcher
        appId: cover.appId
        onResponse: {
            if (!cover.engaged || token !== cover.windowWatch) return
            var reply
            try { reply = JSON.parse(payload) } catch (e) {}
            cover.observe(reply)
            if (cover.engaged && (!reply || !reply.returnValue || reply.subscribed === false)) fallback.start()
        }
        onError: if (cover.engaged && token === cover.windowWatch) fallback.start()
    }
    function queryWindow() {
        if (!engaged || querying) return
        var token = generation
        querying = true
        client.call('luna://com.webos.surfacemanager/getForegroundAppInfo', {}, function(reply) {
            if (generation !== token || !engaged) return
            querying = false
            observe(reply)
        })
    }
    function release() {
        if (!engaged) return
        var mapped = targetMapped
        generation++
        fallback.stop(); deadline.stop()
        var token = windowWatch
        windowWatch = 0
        if (token) watcher.cancel(token)
        engaged = false
        released(mapped)
    }
    Timer { id: fallback; interval: 80; repeat: true; triggeredOnStart: true; onTriggered: cover.queryWindow() }
    Timer { id: deadline; interval: 12000; onTriggered: cover.release() }
}
