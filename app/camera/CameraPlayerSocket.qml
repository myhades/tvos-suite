import QtQuick 2.9
import QtWebSockets 1.1

// This transport accepts one complete JPEG per binary message.
// Decode at most one image at a time; keep presenting the previous texture.
Item {
    id: player
    property url source
    property string subscribe: ""
    property int front: -1
    property bool decoding: false
    property double nextDecode: 0
    readonly property bool presentedFrame: front >= 0 && fresh.running && socket.status === WebSocket.Open
    Timer { id: fresh; interval: 3000 }
    Timer {
        id: watchdog
        interval: 16000
        onTriggered: {
            socket.active=false;
            reconnect.restart();
        }
    }
    Timer { id: reconnect; interval: 1800; onTriggered: socket.active=true }
    readonly property Item frameTexture: front === 1 ? second : first
    readonly property bool hasFrame: presentedFrame
    readonly property real frameAspect: {
        var size = front === 1 ? second.sourceSize : first.sourceSize;
        return size.width / Math.max(1, size.height);
    }

    function receive(data) {
        if (decoding || Date.now() < nextDecode) return;
        var bytes = new Uint8Array(data);
        if (bytes.length < 4 || bytes.length > 2 * 1024 * 1024 ||
                bytes[0] !== 255 || bytes[1] !== 216) return;
        // Qt.btoa converts binary strings to UTF-8. Encode the original JPEG bytes.
        var alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var chunks = [];
        var chunk = "";
        for (var i = 0; i < bytes.length; i += 3) {
            var word = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
            chunk += alphabet[word >>> 18] + alphabet[(word >>> 12) & 63] +
                     (i + 1 < bytes.length ? alphabet[(word >>> 6) & 63] : "=") +
                     (i + 2 < bytes.length ? alphabet[word & 63] : "=");
            if (chunk.length === 4096) { chunks.push(chunk); chunk = ""; }
        }
        chunks.push(chunk);
        decoding = true;
        nextDecode = Date.now() + 83;
        var back = front === 0 ? second : first;
        back.source = "";
        back.frameTime = Date.now();
        back.source = "data:image/jpeg;base64," + chunks.join("");
    }

    function lastSnapshot() {
        if (front < 0) return null;
        var image = front === 1 ? second : first;
        return {jpeg: image.source.toString().slice("data:image/jpeg;base64,".length), timestamp: image.frameTime};
    }
    function complete(index, status) {
        if (status === Image.Ready) { front = index; fresh.restart(); watchdog.restart(); }
        if (status === Image.Ready || status === Image.Error) decoding = false;
    }
    WebSocket {
        id: socket
        url: player.source
        active: url.toString() !== ""
        onStatusChanged: {
            if (status === WebSocket.Open) {
                watchdog.restart();
                if (player.subscribe) sendTextMessage(player.subscribe);
            }
            if ((status === WebSocket.Error || status === WebSocket.Closed) && active) {
                watchdog.stop();
                fresh.stop();
                active=false;
                reconnect.restart();
            }
        }
        onBinaryMessageReceived: player.receive(message)
    }
    Image {
        id: first; anchors.fill: parent
        property double frameTime: 0
        asynchronous: true; cache: false; visible: player.front === 0
        onStatusChanged: player.complete(0, status)
    }
    Image {
        id: second; anchors.fill: parent
        property double frameTime: 0
        asynchronous: true; cache: false; visible: player.front === 1
        onStatusChanged: player.complete(1, status)
    }
}
