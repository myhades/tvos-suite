import QtQuick 2.9

Item {
    id: art
    property var requested: null
    property real cornerRadius: 42
    function key(app) { return app ? JSON.stringify([app.id, app.tile, app.tileSource, app.planes, app.icon, app.color, app.name]) : ''; }
    readonly property string requestedKey: key(requested)
    property string settledKey: ''
    property bool firstShown: true
    readonly property var shown: firstShown ? first : second
    readonly property var incoming: firstShown ? second : first
    property real mix: 0
    property int presence: 0

    // Clip the blended artwork once so the antialiased corners keep the same coverage during a swap.
    layer.enabled: presence > 0
    layer.smooth: true
    layer.effect: ShaderEffect {
        readonly property size px: Qt.size(art.width, art.height)
        readonly property real radius: art.cornerRadius
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform highp vec2 px;
            uniform highp float radius;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 q = (abs(qt_TexCoord0 - 0.5) - 0.5) * px + radius;
                highp float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
                gl_FragColor = texture2D(source, qt_TexCoord0) * (clamp(0.5 - dist, 0.0, 1.0) * qt_Opacity);
            }"
    }

    onRequestedKeyChanged: {
        dwell.stop();
        settledKey = '';
        if (!requestedKey) {
            fade.stop();
            mix = 0;
            presence = 0;
            incoming.app = null;
        } else if (presence) {
            dwell.restart();
        } else {
            settledKey = requestedKey;
            updateArtwork();
        }
    }
    Timer {
        id: dwell
        interval: 100
        onTriggered: { art.settledKey = art.requestedKey; art.updateArtwork(); }
    }
    function updateArtwork() {
        if (!settledKey || settledKey !== requestedKey || fade.running) return;
        if (key(shown.app) === settledKey) { presence = 1; return; }
        if (key(incoming.app) !== settledKey) {
            incoming.app = requested;
            Qt.callLater(updateArtwork);
            return;
        }
        if (!incoming.ready) return;
        if (!presence) finishSwap();
        else fade.begin();
        presence = 1;
    }
    function finishSwap() {
        firstShown = !firstShown;
        mix = 0;
        incoming.app = null;
    }
    Timer {
        id: fade
        interval: 8; repeat: true
        property double startedAt: 0
        function begin() { startedAt = Date.now(); restart(); }
        onTriggered: {
            var t = Math.max(0, Math.min(1, (Date.now() - startedAt) / 260));
            art.mix = (1 - Math.cos(Math.PI * t)) / 2;
            if (t === 1) { stop(); art.finishSwap(); art.updateArtwork(); }
        }
    }
    // Keep the outgoing image opaque underneath the incoming one for a continuous blend.
    SettingsArtworkSlot {
        id: first; anchors.fill: parent
        z: art.firstShown ? 0 : 1; opacity: art.firstShown ? 1 : art.mix
        onReadyChanged: if (ready) Qt.callLater(art.updateArtwork)
    }
    SettingsArtworkSlot {
        id: second; anchors.fill: parent
        z: art.firstShown ? 1 : 0; opacity: art.firstShown ? art.mix : 1
        onReadyChanged: if (ready) Qt.callLater(art.updateArtwork)
    }
}
