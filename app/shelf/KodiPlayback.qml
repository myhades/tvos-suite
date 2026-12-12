import QtQuick 2.9

Timer {
    id: playback
    property url statusFile
    property string requestId: ''
    property string itemTitle: ''
    property double deadline: 0
    property bool reading: false
    signal requested(string token)
    signal failed(string title)
    interval: 700
    repeat: true
    running: !!requestId

    function begin(key, title) {
        if (requestId) return;
        itemTitle = title;
        var now = Date.now();
        deadline = now + 75000;
        requestId = now + ':' + key;
        requested(requestId);
    }
    function fail(token) {
        if (token !== requestId) return;
        requestId = '';
        failed(itemTitle);
    }
    onTriggered: {
        if (reading) { if (Date.now() >= deadline) fail(requestId); return; }
        var token = requestId, xhr = new XMLHttpRequest();
        reading = true;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            reading = false;
            if (requestId !== token) return;
            var state = (xhr.responseText || '').trim().split(/\s+/);
            if (state[0] === token && (state[1] === 'playing' || state[1] === 'cancelled')) requestId = '';
            else if ((state[0] === token && state[1] === 'failed') || Date.now() >= deadline) fail(token);
        };
        xhr.open('GET', statusFile);
        try { xhr.send(); } catch (e) { reading = false; fail(token); }
    }
}
