import QtQuick 2.9
import QtQuick.Window 2.3
import "../design/materials"

// Shared by cold Home and the Welcome handoff. Prime the two small HUD
// materials while the control panel is still being incubated.
// Keep real screen capture, network sessions and live media out of this pass.
Loader {
    id: pass
    property var center
    property var hud
    property bool inBackground
    property bool firstScreen
    property bool waitingForHome
    property bool framePresented: false
    property bool holding
    property bool finished: false
    property int completed: 0

    function prime() {
        if (!center) return;
        if (!center.requested) center.prime();
        if (interrupted || center.failed) finish();
    }
    function finish() {
        if (finished) return;
        finished=true;
        if (holding && Window.window) Window.window.update();
    }
    function painted() {
        if (++completed === 3) Qt.callLater(finish);
    }
    // A real key, notification or handoff wins immediately. A hidden preload
    // can keep the QML objects but cannot rely on render callbacks.
    readonly property bool interrupted: inBackground || center.requested || hud.glassActive
    onInterruptedChanged: if (interrupted) finish()
    // Welcome and updates cover the first frame. Cold Home overlaps
    // panel creation with artwork loading until the visible tiles are ready.
    Connections {
        target: pass.Window.window
        enabled: pass.active && pass.waitingForHome && !pass.framePresented
        onFrameSwapped: pass.framePresented = true
    }
    // Bound the extra wait if the driver misses an offscreen callback.
    Timer {
        interval: pass.holding ? 1500 : 360
        running: pass.firstScreen && !pass.finished
        onTriggered: pass.finish()
    }

    // Render tiny copies outside the viewport. The panel and volume material
    // themselves stay in their normal state, with no live scene attached.
    active: !finished && !interrupted && center.priming
    x: -8; y: -8; width: 1; height: 1
    enabled: false
    sourceComponent: Item {
        Loader {
            active: !!pass.center.item && !!pass.center.item.controlsPanel
            sourceComponent: ShaderEffectSource {
                width: 1; height: 1; live: false
                textureSize: Qt.size(32,32)
                // Include the header, avatar and backdrop shaders. The source
                // must never appear over Home or be hidden during a real open.
                hideSource: true
                sourceItem: pass.active ? pass.center.item : null
                onScheduledUpdateCompleted: pass.painted()
            }
        }
        ShaderEffectSource {
            width: 1; height: 1; live: false
            textureSize: Qt.size(4,16)
            sourceItem: pass.hud.volumeMaterial
            onScheduledUpdateCompleted: pass.painted()
        }
        ShaderEffectSource {
            width: 1; height: 1; live: false
            textureSize: Qt.size(16,8)
            hideSource: true
            sourceItem: NotificationGlass { width: 32; height: 16; radius: 8 }
            onScheduledUpdateCompleted: pass.painted()
        }
    }
}
