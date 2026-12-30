import QtQuick 2.9
import "../design/motion"
import "../ui"
import "HomeMotion.js" as Motion

// The same launch ticket owns its reply, cover and return-frame deadline.
Item {
    id: motion
    property var underlyingApp: null
    property string failureTitle: ''
    property string failureDetail: ''
    property bool showingFailure: false
    signal externalTransitionStarted(bool entering)
    property Item destination: null
    property Item originTile: null
    readonly property bool posterTarget: !!originTile && !!originTile.posterKey
    property var posterReturn: null
    readonly property Item hiddenTile: !Accessibility.reduced && drawsCard && !untargeted ? originTile : null
    property var app: null
    property rect origin: Qt.rect(0, 0, 0, 0)
    property string phase: "idle"
    property alias elapsed: clock.elapsed
    property var cover: null
    property var resolveReturnTarget: null
    property var dispatch: null
    property var earlyReply: null
    property bool parallelLaunch: false
    property bool untargeted: false
    property bool waitingForReturnFrame: false
    property int serial: 0
    readonly property int earlyFailureMs: 1000
    property url recentImage: ''
    property var previewFrames: ({})
    property var visited: ({})
    property bool resumeFrame: false
    readonly property bool moving: phase === "opening" || phase === "closing"
    readonly property bool covered: phase === "covered" || phase === "pending"
    // Read phase once. During opening -> pending, moving and covered can
    // notify in different orders and briefly unload the active card.
    readonly property bool drawsCard: phase === "opening" || phase === "closing" ||
        phase === "covered" || phase === "pending" || phase === "failed" || phase === "returnPending"

    function suspendLocalDestination() {
        if (phase === 'inside')
            underlyingApp = {entry: app, tile: originTile, bounds: origin, surface: destination, untargeted: untargeted};
    }
    function open(entry, tile, bounds, surface, commit, coverTarget) {
        if (drawsCard) return false;
        suspendLocalDestination();
        serial++;
        untargeted = !bounds;
        recentImage = '';
        resumeFrame = !!visited[entry.id];
        app = entry;
        origin = bounds || Qt.rect(0,0,width,height);
        originTile = bounds ? tile : null;
        posterReturn = posterTarget ? {appId: entry.id, key: originTile.posterKey, until: Date.now() + 15000} : null;
        destination = surface;
        dispatch = commit;
        earlyReply = null;
        parallelLaunch = !!(cover && coverTarget && commit && !surface);
        elapsed = 0;
        phase = "opening";
        clock.play(untargeted ? Motion.entryPageZoom.duration : Motion.openCard.duration);
        if (!surface) externalTransitionStarted(true);
        if (parallelLaunch) {
            cover.begin(coverTarget);
            dispatchOnce();
        }
        return true;
    }
    function dispatchOnce() {
        if (!dispatch || (phase !== 'opening' && phase !== 'pending')) return;
        var send = dispatch;
        dispatch = null;
        replyDeadline.restart();
        send(serial);
    }
    function returnHome(waitForFrame) {
        if (!app || (!covered && phase !== "inside" && phase !== "failed" && phase !== "returnPending")) return false;
        watchdog.stop(); replyDeadline.stop(); earlyReturn.stop();
        var ticket = posterReturn;
        posterReturn = null;
        var key = ticket && ticket.appId === app.id && Date.now() <= ticket.until ? ticket.key : '';
        var target = !untargeted && resolveReturnTarget ? resolveReturnTarget(app.id, !!destination, key) : null;
        untargeted = !target || !target.bounds;
        originTile = untargeted ? null : target.tile;
        origin = untargeted ? Qt.rect(0, 0, width, height) : target.bounds;
        elapsed = 0;
        phase = "closing";
        waitingForReturnFrame = !!waitForFrame;
        if (!waitingForReturnFrame) clock.play(untargeted ? Motion.untargetedHome.duration : Motion.closeCard.duration);
        if (!destination) externalTransitionStarted(false);
        return true;
    }
    function returnFramePresented() {
        if (!waitingForReturnFrame || phase !== 'closing') return;
        waitingForReturnFrame = false;
        clock.play(untargeted ? Motion.untargetedHome.duration : Motion.closeCard.duration);
    }
    function returnExternal(entry, frame, waitForFrame) {
        if (phase === 'closing' || phase === 'opening' || !entry) return false;
        if (phase === 'inside') underlyingApp = { entry: app, tile: originTile, bounds: origin, surface: destination, untargeted: untargeted };
        serial++;
        dispatch = null; earlyReply = null; parallelLaunch = false;
        app = entry; destination = null; originTile = null;
        recentImage = frame || '';
        resumeFrame = !!visited[entry.id];
        untargeted = false;
        phase = 'covered';
        return returnHome(waitForFrame);
    }
    function cancel() {
        clock.stop(); watchdog.stop(); earlyReturn.stop();
        waitingForReturnFrame = false;
        replyDeadline.stop();
        showingFailure = false;
        dispatch = null; earlyReply = null; parallelLaunch = false; recentImage = '';
        if (cover && cover.engaged) cover.release();
        var previous = underlyingApp;
        underlyingApp = null;
        destination = previous ? previous.surface : null;
        originTile = previous ? previous.tile : null;
        app = previous ? previous.entry : null;
        if (previous) origin = previous.bounds;
        phase = previous ? 'inside' : 'idle';
        untargeted = previous ? previous.untargeted : false;
    }
    function wentAway() {
        watchdog.stop();
        if (!parallelLaunch) replyDeadline.stop();
        if (phase === "opening" && !destination && !parallelLaunch) cancel();
    }
    function checkUnmappedLaunch() { if (phase === 'covered') watchdog.restart(); }
    function complete() {
        if (phase === "closing") { cancel(); return; }
        if (phase !== "opening") return;
        phase = destination ? "inside" : "pending";
        if (!parallelLaunch) dispatchOnce();
        var reply = earlyReply;
        earlyReply = null;
        if (reply) applyReply(reply);
        if (parallelLaunch && cover.engaged) cover.finishAnimation();
    }
    function resolveLaunch(ticket, success, title, detail, away) {
        if (ticket !== serial || (phase !== 'pending' && !(parallelLaunch && phase === 'opening'))) return false;
        replyDeadline.stop();
        var reply = { success:success, title:title, detail:detail, away:away,
                      early:Date.now() - clock.started <= earlyFailureMs };
        if (phase === 'opening') { earlyReply = reply; return true; }
        applyReply(reply);
        return true;
    }
    function applyReply(reply) {
        if (!reply.success && cover && cover.engaged) cover.release();
        if (reply.success) {
            if (app && previewFrames[app.id]) { visited[app.id] = true; resumeFrame = true; }
            phase = 'covered';
            if (!reply.away && !(cover && cover.engaged)) watchdog.restart();
        } else if (reply.early) {
            phase = 'returnPending';
            earlyReturn.finishWhenDue();
        } else {
            failureTitle = reply.title;
            failureDetail = reply.detail;
            phase = 'failed';
            showingFailure = true;
        }
    }
    function adoptSettings(entry, surface) {
        posterReturn = null;
        serial++;
        destination = surface;
        app = entry;
        untargeted = false;
        phase = 'inside';
    }
    function adoptResumedTask(entry, frame) {
        posterReturn = null;
        suspendLocalDestination();
        serial++;
        destination = null;
        originTile = null;
        untargeted = true;
        app = entry;
        recentImage = frame || '';
        resumeFrame = true;
        phase = 'covered';
    }
    Timer {
        id: earlyReturn
        function finishWhenDue() {
            if (motion.phase !== 'returnPending') return;
            var remaining = clock.started + motion.earlyFailureMs - Date.now();
            if (remaining <= 0) motion.returnHome();
            else { interval = remaining; restart(); }
        }
        onTriggered: finishWhenDue()
    }
    Timer {
        id: replyDeadline; interval: 15000
        onTriggered: motion.resolveLaunch(motion.serial, false, motion.failureTitle, Ui.text('The TV didn’t respond.'), false)
    }
    MotionClock {
        id: clock
        // The first allocation of the card and blur textures can stall either
        // direction. Don't skip the steep part of the curve after a slow swap.
        maxStep: motion.moving ? (motion.untargeted ? 40 : 28) : 0
        onFinished: motion.complete()
    }
    // A successful Luna reply may still leave Home in the foreground.
    Timer { id: watchdog; interval: 2200; onTriggered: motion.returnHome() }

}
