import QtQuick 2.9

// Qt 5.12 on webOS has an image decoder but no QtWebSockets plugin.
Item {
    id: player
    property url source
    property int front: -1
    property int serial: 0
    readonly property bool presentedFrame: front >= 0 && !stale
    readonly property bool hasFrame: presentedFrame
    readonly property Item frameTexture: front === 1 ? second : first
    readonly property real frameAspect: frameTexture.sourceSize.width / Math.max(1, frameTexture.sourceSize.height)
    property bool stale: true
    function lastSnapshot() { return front < 0 ? null : {capture: true}; }
    function requestFrame() {
        if (!source.toString()) return;
        var target = front === 0 ? second : first;
        target.source = source.toString() + "?frame=" + (++serial);
    }
    function complete(index, status) {
        if (status === Image.Ready) {
            front = index;
            stale = false;
            deadline.restart();
            nextFrame.interval = 120;
        } else if (status === Image.Error) {
            stale = true;
            nextFrame.interval = 1500;
        } else return;
        nextFrame.restart();
    }
    onSourceChanged: requestFrame()
    Timer { id: nextFrame; onTriggered: player.requestFrame() }
    Timer { id: deadline; interval: 1800; onTriggered: player.stale = true }
    Image {
        id: first; anchors.fill: parent
        asynchronous: true; cache: false; visible: player.front === 0
        onStatusChanged: player.complete(0, status)
    }
    Image {
        id: second; anchors.fill: parent
        asynchronous: true; cache: false; visible: player.front === 1
        onStatusChanged: player.complete(1, status)
    }
}
