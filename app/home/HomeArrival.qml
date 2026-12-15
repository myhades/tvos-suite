import QtQuick 2.9
import "../design/motion"
import QtQuick.Window 2.3
import "HomeMotion.js" as Motion

Item {
    id: motion
    property bool ready: false
    property bool iconsReady: false
    property bool posterTimedOut: false
    readonly property bool canStart: waiting && iconsReady && (ready || posterTimedOut)
    onCanStartChanged: if (canStart && Window.window) Window.window.update()
    property bool waiting: true
    readonly property int duration: 900
    readonly property real elapsed: clock.elapsed * Motion.wall.duration / duration
    readonly property bool focusReady: elapsed >= 45
    readonly property real zoom: .75 + .25 * Motion.sample(Motion.wall, elapsed)
    readonly property real wallpaperLight: Motion.sample(Motion.light, elapsed)
    readonly property real drawerOffset: 0.315 * (1 - Motion.sample(Motion.drawer, elapsed))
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
        firstFrameLimit.restart();
        if (Window.window) Window.window.update();
    }
    function begin() {
        if (!canStart) return;
        waiting = false;
        firstFrameLimit.stop();
        clock.play(duration);
    }
    Connections {
        target: motion.Window.window
        enabled: motion.canStart
        onFrameSwapped: motion.begin()
    }
    // An unavailable poster must not prevent the user from reaching the grid.
    Timer { id: firstFrameLimit; interval: 500; running: true; onTriggered: motion.posterTimedOut = true }
    MotionClock { id: clock }
}
