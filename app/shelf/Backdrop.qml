import QtQuick 2.9
import "../ui"
import "../design/motion/Curves.js" as Curves
import "ShelfMotion.js" as Motion

Item {
    id: root
    width: 1920; height: 1080
    property url player: ""
    property bool canPlay: false
    property bool previewSound: false
    property real frostLevel: 0
    property real arrivalZoom: 1
    property bool settlingArrival: false
    property real gridFrost: 0
    property real gridShade: 0
    property bool lightAppearance: false
    AppearanceFade { id: appearance; light: root.lightAppearance; showing: root.visible }
    readonly property var appearanceGround: [
        Qt.tint("#232325", Qt.rgba(245/255,244/255,242/255,appearance.value)),
        Qt.tint("#18181a", Qt.rgba(222/255,222/255,225/255,appearance.value))
    ]
    property bool showShelfScrim: true
    property real detailShade: 0
    readonly property real shelfScrim: showShelfScrim ?
        (back.needsScrim ? 1 - mix : 0) + (front.needsScrim ? mix : 0) : 0
    property int dissolveMs: 550
    property size artSize: Qt.size(1920, 1080)
    property bool fitPhotos: false

    property int frontIndex: 0
    readonly property var front: frontIndex === 0 ? l0 : l1
    readonly property var back: frontIndex === 0 ? l1 : l0
    readonly property real mix: front.progress
    property bool wallDissolve: false
    property int pageDirection: 0
    property real pageProgress: 1
    property real pathStart: 0
    property real incomingStart: 0
    property real outgoingStart: 0
    property bool rewindBridge: false
    readonly property real pageEdge: Motion.pageEdge(pageDirection, pageProgress)
    function layerAt(index) { return index === 0 ? l0 : l1; }
    function pageOffset(entering) {
        var remaining = (1 - pageProgress) / Math.max(0.000001, 1 - pathStart);
        var end = entering ? 0 : -pageDirection * width * (rewindBridge ? 1 : Motion.pageTravel);
        var start = entering ? incomingStart : outgoingStart;
        return end + (start - end) * remaining;
    }
    property var shownScene: null
    property var pending: null
    property var queued: null
    readonly property bool turning: pageDirection !== 0 || !!(pending && pending.turn) || !!(queued && queued.turn)

    function acceptsManualPage() {
        if (!turning) return true;
        if (!pageDirection || pending || queued || rewindBridge) return false;
        // After reversing, measure travel from the seam where the reversal began.
        return pageProgress >= pathStart + (1 - pathStart) * 0.82;
    }

    signal shown(var scene)
    signal loadFailed(var scene)
    signal bridgeFinished(string provider)

    function discardPending() {
        queued = null;
        if (pending) {
            pending = null;
            back.visible = false;
        }
    }
    function show(scene) {
        if (shownScene && scene.key === shownScene.key) {
            discardPending();
            if (scene.items !== shownScene.items || scene.item !== shownScene.item || scene.mark !== shownScene.mark) {
                front.scene = scene;
                shownScene = scene;
                shown(scene);
            }
            return;
        }
        if (pageDirection && scene.turn && back.scene && back.scene.key === scene.key) {
            // Both images are still resident. Reverse the boundary from the displayed frame.
            var remaining = pageProgress, returnFrom = back.offset, leaveFrom = front.offset;
            pages.stop();
            queued = null;
            front.z = 0;
            back.z = 1;
            frontIndex = 1 - frontIndex;
            front.scene = scene;
            shownScene = scene;
            pageDirection = -pageDirection;
            pathStart = 1 - remaining;
            incomingStart = returnFrom;
            outgoingStart = leaveFrom;
            animatePage(Motion.manualPage, 1 - remaining, Motion.manualPage.duration * remaining);
            shown(scene);
            return;
        }
        if (fade.running || pageDirection) {
            var firstRequest = !queued;
            if (!queued || queued.key !== scene.key || scene.turn) queued = scene;
            if (pageDirection && firstRequest) {
                // Make room for a third image without jumping either visible panel.
                var current = pageProgress;
                pages.stop();
                var manual = scene.turn && !scene.turn.automatic;
                var timing = manual ? Motion.manualPageTail : Motion.manualPage;
                var limit = manual ? timing.duration : 180;
                animatePage(timing, current, Math.min(limit, (1 - current) * Motion.manualPage.duration));
            }
            return;
        }
        if (pending && pending.key === scene.key) return;
        discardPending();
        var target = back;
        target.progress = 0;
        target.visible = true;
        target.z = 0;
        target.iconColor = scene.iconColor || '#3a3c46';
        target.shelfIcon = scene.shelfIcon || '';
        target.wallGround = scene.style === 'row';
        target.sceneGradient = scene.gradient || null;
        target.src = scene.src || '';
        pending = scene;
        checkReady(target);
    }
    function checkReady(target) {
        if (!pending || target !== back) return;
        if (target.failed) {
            var failedScene = pending;
            discardPending();
            loadFailed(failedScene);
            return;
        }
        if (!target.ready) return;
        var scene = pending, previous = shownScene;
        pending = null;
        var dir = 0;
        if (previous && scene.horizontal && previous.slot >= 0 && scene.slot >= 0) {
            if (previous.appId === scene.appId) {
                if (!previous.item && scene.item) dir = front.direction;
            } else dir = scene.direction || 0;
        }
        var turn = scene.turn && previous && previous.appId === scene.appId &&
                   previous.style === 'carousel' && scene.style === 'carousel' ? scene.turn : null;
        if (turn) {
            rewindBridge = !!turn.bridge;
            pathStart = 0;
            outgoingStart = front.offset;
            incomingStart = turn.direction * width * Motion.pageTravel;
            front.beginEntry(0);
            pageProgress = 0;
            pageDirection = turn.direction;
        }
        wallDissolve = !!previous && !scene.horizontal && !turn && scene.style === 'row' && previous.appId !== scene.appId;
        target.beginEntry(turn ? 0 : dir);
        target.z = 1;
        front.z = 0;
        target.scene = scene;
        frontIndex = target === l0 ? 0 : 1;
        shownScene = scene;
        if (turn) {
            target.progress = 1;
            var timing = turn.bridge ? Motion.bridgePage : turn.landing ? Motion.landingPage :
                         turn.wrap ? Motion.wrapPage : turn.automatic ? Motion.automaticPage : Motion.manualPage;
            animatePage(timing, 0, timing.duration);
        } else if (previous && !settlingArrival) {
            fade.target = target;
            fade.duration = dir ? Motion.fadeMs : dissolveMs;
            fade.easing.type = dir ? Easing.Bezier : Easing.InOutSine;
            if (dir) fade.easing.bezierCurve = Motion.fadeCurve;
            fade.start();
        } else {
            target.progress = 1;
            back.visible = false;
            wallDissolve = false;
        }
        shown(scene);
    }
    function animatePage(timing, from, duration) {
        pageProgress = from;
        pages.from = from;
        pages.duration = Math.max(1, duration);
        pages.timing = timing;
        pages.startedAt = Date.now();
        pages.restart();
    }
    function finishTransition() {
        var finishedBridge = rewindBridge;
        rewindBridge = false;
        back.visible = false;
        wallDissolve = false;
        pageDirection = 0;
        if (queued) { var next = queued; queued = null; show(next); }
        else if (finishedBridge && front.scene) bridgeFinished(front.scene.appId);
    }
    Timer {
        id: pages
        interval: 1; repeat: true
        property real from: 0
        property real duration: 1
        property double startedAt: 0
        property var timing
        onTriggered: {
            var elapsed = Date.now() - startedAt;
            var fraction = elapsed < 0 ? 1 : elapsed / duration;
            root.pageProgress = from + (1 - from) * Curves.progressAt(timing, fraction);
            if (fraction >= 1) { stop(); root.finishTransition(); }
        }
    }
    NumberAnimation {
        id: fade
        property: "progress"; from: 0; to: 1
        easing.type: Easing.InOutSine
        onStopped: root.finishTransition()
    }

    SceneLayer {
        id: l0; backdrop: root; frostLevel: root.frostLevel; artSize: root.artSize
        onReadyChanged: root.checkReady(l0)
        onFailedChanged: root.checkReady(l0)
    }
    SceneLayer {
        id: l1; backdrop: root; frostLevel: root.frostLevel; artSize: root.artSize; visible: false
        onReadyChanged: root.checkReady(l1)
        onFailedChanged: root.checkReady(l1)
    }
}
