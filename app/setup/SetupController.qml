import QtQuick 2.9

// No page order or automatic navigation. The setup view owns when to load and advance.
QtObject {
    id: setup
    property var host
    property var status: null
    property bool busy: false
    readonly property bool ready: !!status && !!status.ready
    readonly property bool pending: ready && !status.complete
    readonly property bool preview: !!host && (!host.onTv || !!host.previewReturn)

    function request(action, data, done) {
        if (busy) { if (done) done(false, "busy"); return; }
        busy = true;
        function receive(reply, error) {
            busy = false;
            if (reply && !reply.error) {
                var next = {};
                for (var key in status) next[key] = status[key];
                for (var field in reply) next[field] = reply[field];
                status = next;
                if (done) done(true, "");
            } else if (done) done(false, error || (reply && reply.error) || "unavailable");
        }
        if (!preview) {
            host.maintenanceRequest(action, data, receive);
            return;
        }
        // Preview state stays in memory. Never read or write device backups here.
        Qt.callLater(function() {
            if (action === "info") receive(status || {ready:true, complete:false, step:"",
                imported:false, selected:false, useHome:false, backups:[], automatic:false, privacy:host.privacyEnabled});
            else if (action === "setup-save") receive(data);
            else if (action === "setup-finish") receive({complete:true, selected:data.useHome,
                useHome:data.useHome, step:"", imported:false});
            else if (action === "auto-setting") receive({automatic:data.enabled});
            else receive(null, "unavailable");
        });
    }
    function load(done) { request("info", {page:"setup"}, done); }
    function save(step, useHome, done) {
        request("setup-save", {step:step, useHome:useHome}, done);
    }
    function finish(useHome, done) { request("setup-finish", {useHome:useHome}, done); }
    function setAutomatic(enabled, done) { request("auto-setting", {enabled:enabled}, done); }
    // Success restarts the launcher. The next load returns the saved continuation.
    function restore(file, password, resumeStep, done) {
        request("import", {file:file, password:password, resumeStep:resumeStep}, done);
    }
}
