import QtQuick 2.9
import "../platform/webos"

// A page or overlay change can assign a new selection without the user moving focus.
Loader {
    id: feedback
    property url directory
    property string route
    property int menuDepth: 0
    property string selection
    property string focusCue
    property real focusX: 0.5   // Normalized horizontal center of the destination.
    property real panWidth: 1.0  // 0 centres the image, 1 spans the full stereo field.
    property double lastFocus: 0
    property bool foreground: true
    property bool clicksEnabled: true
    property bool effectsEnabled: true
    property bool screenSaverAudio: false
    readonly property bool silent: !foreground || !clicksEnabled || screenSaverAudio
    readonly property bool standby: !foreground || screenSaverAudio || (!clicksEnabled && !effectsEnabled)
    property var previous: null
    readonly property var player: typeof previewNavigationSounds !== 'undefined' ? previewNavigationSounds : item
    active: typeof previewNavigationSounds === 'undefined'
    source: "../platform/webos/NavigationSoundBank.qml"
    // Let the longest navigation tail finish, then release the device to the
    // foreground app (which might be switching the TV to a movie audio format).
    Timer {
        interval: 1200
        running: feedback.standby && !feedback.screenSaverAudio
        onTriggered: if (feedback.player) feedback.player.setAudible(false)
    }
    onStandbyChanged: if (!standby && player) player.setAudible(true)
    onScreenSaverAudioChanged: if (screenSaverAudio && player) player.setAudible(false)
    onLoaded: item.directory = Qt.binding(function () { return feedback.directory; })
    onDirectoryChanged: if (typeof previewNavigationSounds !== "undefined")
        previewNavigationSounds.setMono(Accessibility.mono)
    onRouteChanged: Qt.callLater(settle)
    onMenuDepthChanged: Qt.callLater(settle)
    onSelectionChanged: Qt.callLater(settle)
    Component.onCompleted: Qt.callLater(settle)

    function applicationStep(forward) {
        if (foreground && effectsEnabled && !screenSaverAudio && player) {
            player.setAudible(true);
            player.play(forward ? 'navigation_push' : 'navigation_pop', 1, 1);
        }
    }

    function focusSound(cue, x) {
        var now = Date.now(), interval = now - lastFocus;
        if (interval >= 0 && interval < 45) return;
        lastFocus = now;
        // Per-onset gain, leaving existing tails alone. Recover to the authored
        // level after a pause. These tuning values are local to the launcher.
        var t = interval < 0 ? 1 : Math.max(0, Math.min(1, (interval - 65) / 355));
        var gain = Math.pow(10, -5 * (1 - t * t * (3 - 2 * t)) / 20);
        if (Accessibility.mono) {
            player.play(cue, gain, gain);
            return;
        }
        if (route === '' && (cue === 'focus_change_app_icon' || cue === 'focus_change_large')) {
            var angle = Math.PI / 2 * Math.max(0, Math.min(1, .5 + (x - .5) * panWidth));
            // Match the RMS of the bundled stereo recordings by attenuating the louder channel.
            var wall = cue === 'focus_change_large';
            player.play(cue, gain * Math.cos(angle) * (wall ? .76127 : 1),
                             gain * Math.sin(angle) * (wall ? 1 : .97716));
            return;
        }
        var pan = 0.38 * Math.max(-1, Math.min(1, 2 * x - 1));
        player.play(cue, gain * (1 - Math.max(0, pan)), gain * (1 + Math.min(0, pan)));
    }

    function settle() {
        var before = previous;
        previous = { route: route, menuDepth: menuDepth, selection: selection };
        if (!before || silent || !player) return;
        if (before.route !== route || before.menuDepth !== menuDepth) return;
        if (selection !== before.selection && focusCue) {
            focusSound(focusCue, focusX);
        }
    }
}
