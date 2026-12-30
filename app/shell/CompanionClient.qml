import QtQuick 2.9

QtObject {
    id: client
    property bool polling: true
    property string address
    property bool busy: false
    property string visibleNotice: ""
    property string noticeMode: "text"
    onNoticeModeChanged: if (visibleNotice) Qt.callLater(reportNotice)
    function reportNotice() {
        request("/ui/notice", {id: visibleNotice, mode: noticeMode});
    }
    onVisibleNoticeChanged: reportNotice()
    property Timer noticeHeartbeat: Timer {
        interval: 800
        repeat: true
        running: !!client.visibleNotice && !!client.address
        onTriggered: client.reportNotice()
    }
    property var pairing: null
    property string dismissedPairing: ""
    property var catalog: null
    property string catalogKey: ""
    property var software: null
    property var settings: null
    readonly property var environment: settings && settings.enabled && settings.paired && settings.connected &&
                                       catalog && catalog.environment || ({})
    property int updateGeneration: 0
    signal notification(var event)
    signal doorbell(var event)
    signal doorbellRenew(var event)

    onPairingChanged: {
        pairingTimeout.stop();
        if (pairing) {
            var remaining = pairing.remainingMs === undefined ? 60000 : pairing.remainingMs;
            pairingTimeout.interval = Math.max(1, Math.min(60000, remaining));
            pairingTimeout.start();
        }
    }

    function request(path, payload, complete) {
        if (!address) return;
        var req = new XMLHttpRequest();
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE) return;
            var result = null;
            try { result = JSON.parse(req.responseText); } catch (e) {}
            if (complete) complete(req.status === 200 ? result : null, result && result.error);
        };
        req.open(payload ? "POST" : "GET", address + path);
        if (payload) req.setRequestHeader("Content-Type", "application/json");
        req.send(payload ? JSON.stringify(payload) : "");
    }

    function update() {
        if (busy) return;
        busy = true;
        var generation = updateGeneration;
        request("/ui", null, function(state) {
            busy = false;
            if (generation !== updateGeneration) return;
            if (!state) {
                pairing = null;
                if (settings && settings.connected) settings = Object.assign({}, settings, {connected: false});
                return;
            }
            var challenge = state.pairing && state.pairing.id !== dismissedPairing ? state.pairing : null;
            if ((pairing || {}).id !== (challenge || {}).id) pairing = challenge;
            if (JSON.stringify(state.settings) !== JSON.stringify(settings)) settings = state.settings || null;
            if ((state.software || software) && JSON.stringify(state.software || null) !== JSON.stringify(software))
                software = state.software || null;
            var key = JSON.stringify(state.catalog);
            if (key !== catalogKey) { catalogKey = key; catalog = state.catalog; }
            (state.events || []).forEach(function(event) {
                if (event.type === "doorbell") client.doorbell(event);
                if (event.type === "doorbellRenew") client.doorbellRenew(event);
                if (event.type === "notification") client.notification(event);
            });
        });
    }

    function setIntegrationEnabled(value, complete) {
        updateSettings("/ui/settings", {field: "enabled", value: value}, complete);
    }

    function unpair(complete) {
        updateSettings("/ui/unpair", {}, complete);
    }

    function updateSettings(path, payload, complete) {
        updateGeneration++;
        request(path, payload, function(reply, error) {
            updateGeneration++;
            if (reply) {
                settings = reply.settings;
                if (!settings.enabled || path === "/ui/unpair") {
                    pairing = null; catalog = null; catalogKey = "null";
                }
            }
            complete(!!reply, error);
        });
    }

    function cancel() {
        if (!pairing) return;
        dismissedPairing = pairing.id;
        request("/ui/cancel", {id: pairing.id});
        pairing = null;
    }

    function runScene(id, done) {
        request("/ui/scene", {id: id}, function(reply) { if (done) done(!!reply && reply.ok === true); });
    }

    function toggleAccessory(cameraId, id) {
        request("/ui/accessory", {camera_id: cameraId, id: id});
    }

    function cameraSnapshot(id, payload, done) {
        request("/ui/camera-snapshot/" + encodeURIComponent(id), payload, done);
    }

    property Timer pairingTimeout: Timer { onTriggered: client.cancel() }

    property Timer poll: Timer {
        interval: 400
        running: client.polling && client.address !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: client.update()
    }
}

