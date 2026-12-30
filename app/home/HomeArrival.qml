import QtQuick 2.9
import "../ui"
import "../design/motion"
import QtQuick.Window 2.3
import "HomeMotion.js" as Motion

Item {
    id: motion
    property bool ready: false
    property bool iconsReady: false
    property bool posterTimedOut: false
    property bool held: false
    property bool preparingControls: false
    readonly property bool prepared: waiting && ((iconsReady && (ready || posterTimedOut)) || artworkExpired)
    property bool artworkExpired:false
    // Broken artwork or a missing inventory notification cannot block Welcome.
    Timer { interval:motion.held ? 10000 : 3000; running:motion.waiting && !motion.iconsReady; onTriggered:motion.artworkExpired=true }
    readonly property bool canStart: prepared && !held && !preparingControls
    onCanStartChanged: if (canStart && Window.window) Window.window.update()
    property bool waiting: true
    readonly property int duration: 900
    readonly property real elapsedMs: clock.elapsed
    readonly property real elapsed: clock.elapsed * Motion.wall.duration / duration
    readonly property bool finished: clock.elapsed >= duration
    readonly property bool inputReady: elapsed >= 45
    // Start the tile lift and status reveal on the same frame, before the chevron.
    readonly property bool chromeReady: clock.elapsed >= 733
    readonly property real zoom: Accessibility.reduced ? 1 : .75 + .25 * Motion.sample(Motion.wall, elapsed)
    readonly property real wallpaperLight: Motion.sample(Motion.light, elapsed)
    readonly property real drawerOffset: Accessibility.reduced ? 0 : 0.315 * (1 - Motion.sample(Motion.drawer, elapsed))
    readonly property real drawerLight: Motion.sample(Motion.drawerLight, elapsed)

    // A hidden preload has no swap to start the arrival clock. Its first
    // visible frame is the destination of a return, not a second cold boot.
    function settle() {
        firstFrameLimit.stop();
        clock.stop();
        waiting = false;
        clock.elapsed = duration;
    }
    function replay() {
        clock.stop();
        clock.elapsed = 0;
        waiting = true;
        posterTimedOut = false;
        artworkExpired = false;
        firstFrameLimit.restart();
        if (Window.window) Window.window.update();
    }
    function begin() {
        if (!canStart) return;
        firstFrameLimit.stop();
        clock.play(duration);
        waiting = false;
    }
    Connections {
        target: motion.Window.window
        enabled: motion.canStart
        onFrameSwapped: motion.begin()
    }
    // Animation timers can miss the first event-loop turn after the
    // prepaint. Preserve the original time base on that first render.
    Connections {
        target: motion.Window.window
        enabled: clock.running && !motion.inputReady
        onAfterAnimating: clock.elapsed = Math.min(clock.duration, Math.max(0, Date.now() - clock.started))
    }
    // An unavailable poster must not prevent the user from reaching the grid.
    Timer { id: firstFrameLimit; interval: 500; running: true; onTriggered: motion.posterTimedOut = true }
    MotionClock { id: clock }
}
