import QtQuick 2.9

// The settings service acknowledges delivery; the icon helper reports the outcome.
Timer {
    id: job
    property url statusFile
    property bool monitorWorker: true
    property string requestId: ''
    readonly property bool busy: requestId !== ''
    property double deadline: 0
    property bool workerSeen: false
    property var pendingRead: null
    signal requested(string token)
    signal completed(string outcome, var result)
    interval: 500; repeat: true; running: busy && monitorWorker

    function begin() {
        if (busy) return;
        workerSeen = false;
        deadline = Date.now() + 30000;
        requestId = '*:' + Date.now();
        requested(requestId);
    }
    function finish(token, outcome, result) {
        if (!busy || token !== requestId) return;
        requestId = '';
        pendingRead = null;
        completed(outcome, result || {});
    }
    function inspect(token, text) {
        var fields = text.trim().split(/\s+/);
        if (token !== requestId || fields[0] !== token) return;
        if (fields[1] === 'running' && !workerSeen) {
            workerSeen = true;
            deadline = Date.now() + 12 * 60000;
        } else if (['updated', 'partial', 'failed'].indexOf(fields[1]) >= 0) {
            finish(token, fields[1]);
        }
    }
    onTriggered: {
        var token = requestId;
        if (Date.now() >= deadline) { finish(token, 'timeout'); return; }
        if (pendingRead) return;
        var xhr = new XMLHttpRequest();
        pendingRead = xhr;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr !== pendingRead) return;
            pendingRead = null;
            inspect(token, xhr.responseText || '');
        };
        xhr.open('GET', statusFile);
        try { xhr.send(); } catch (e) { pendingRead = null; }
    }
}
