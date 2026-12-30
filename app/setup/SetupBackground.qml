import QtQuick 2.9

// Supply a texture-backed player with source, playing, frameReady, position and
// duration (ms). Paused players preroll a frame. Keep the last frame on EOF.
Item {
    id: scene
    property url poster
    readonly property alias posterItem: still
    property url movie
    property Component player
    property int tailGuard: 450
    property int dissolve: 1600
    property int preroll: 2500
    property int current: 0
    property bool warming: false
    property bool mixing: false
    property real blend: 0
    property var first: null
    property var second: null
    readonly property var primary: current === 0 ? first : second
    readonly property var next: current === 0 ? second : first
    property bool failed:false
    function retire() {
        failed=true;
        mixing=false;
        warming=false;
        blend=0;
    }
    readonly property bool ready: !failed && !!primary && !!primary.item && primary.item.frameReady

    Image {
        id: still
        anchors.fill: parent
        source: scene.poster
        fillMode: Image.PreserveAspectCrop
        visible: !scene.ready
    }
    Repeater {
        model: 2
        onItemAdded: { if (index === 0) scene.first = item; else scene.second = item; }
        // The player is instantiated only while in use or preparing the next pass.
        Loader {
            anchors.fill: parent
            readonly property bool front: scene.current === index
            readonly property int playhead: item ? item.position : 0
            readonly property bool prepared: !!item && item.frameReady
            onPlayheadChanged: {
                if (front) scene.advance(); else scene.blendFrames();
            }
            onStatusChanged: if (status===Loader.Error) Qt.callLater(scene.retire)
            readonly property bool decoderFailed: !!item && item.failed===true
            onDecoderFailedChanged: if (decoderFailed) Qt.callLater(scene.retire)
            onPreparedChanged: if (prepared) scene.advance()
            active: !scene.failed && !!scene.player && !!String(scene.movie) && (front || scene.warming)
            sourceComponent: scene.player
            z: front ? 1 : 2
            opacity: !prepared ? 0 : front ? 1 : scene.blend
            onLoaded: {
                item.source = scene.movie;
                item.playing = Qt.binding(function() {
                    return !!item && (front ? (!item.duration || item.position < item.duration - scene.tailGuard) : scene.mixing);
                });
            }
        }
    }
    function advance() {
        if (failed || !primary || !primary.item || !primary.item.duration || mixing) return;
        var left = primary.item.duration - primary.item.position - tailGuard;
        if (left <= dissolve + preroll) warming = true;
        if (left <= dissolve && next && next.item && next.item.frameReady) {
            mixing = true;
            blend = 0;
        }
    }
    // Use the incoming media clock. A slow render or a delayed decoder cannot
    // fade the outgoing image to an empty or stationary incoming surface.
    function blendFrames() {
        if (!mixing || !next || !next.item) return;
        var t = Math.min(1, next.item.position / dissolve);
        blend = .5 - .5 * Math.cos(Math.PI * t);
        if (t < 1) return;
        current = 1 - current;
        warming = false;
        mixing = false;
        blend = 0;
    }
}
