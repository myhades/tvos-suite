import QtQuick 2.9

// Coordinate SAM requests with real card focus. Floating siblings can briefly
// make Qt report an active window while another app still owns the screen.
QtObject {
    id: coordinator
    property var card
    property var view
    property var overlay
    property var cover
    property var client
    readonly property string overlayRequest: card ? card.parsed(card.launchParams).activateType || '' : ''
    readonly property bool overlayOnly: isOverlay(overlayRequest)
    function isOverlay(kind) {
        return kind === 'shellCenter' || kind === 'shellSaver' || kind === 'shellWarm';
    }

    property int activationGeneration: 0
    function confirmHomeActive(callback) {
        // Dismissing a floating sibling can give this Qt window focus while
        // another application's CARD is still on screen.
        var ticket = ++activationGeneration;
        client.call('luna://com.webos.surfacemanager/getForegroundAppInfo', {}, function(reply) {
            if (ticket !== activationGeneration || !card.active || cover.engaged || !reply || !reply.returnValue) return;
            if ((reply.foregroundAppInfo || []).some(function(w) {
                return !w.displayId && w.primary && w.appId === card.appId && w.windowType === '_WEBOS_WINDOW_TYPE_CARD';
            })) callback();
        });
    }
    function activeChanged() {
        if (!card.ready || cover.engaged) return;
        if (card.active) {
            if (view.waitingForReturnFrame) card.update();
            confirmHomeActive(function() { view.becameActive(); });
        }
        else { activationGeneration++; view.away = true; }
    }
    function launchChanged() {
        if (!card.ready) return;
        var request = card.parsed(card.launchParams);
        if (request.activateType === 'shellWarm') return;
        // The overlayOnly binding may still describe shellWarm in this
        // change handler. Dispatch the request that actually arrived.
        if (isOverlay(request.activateType)) {
            activationGeneration++;
            Qt.callLater(coordinator.openRequestedOverlay);
            return;
        }
        if (cover.engaged) {
            // SAM can also reactivate our card with empty last-input parameters.
            // Only an explicit navigation request interrupts a handoff in progress.
            if (!request.activateType) return;
            view.interruptLaunchCover();
        }
        if (!request.activateType && (view.away || view.returningFromHandoff))
            confirmHomeActive(function() { view.relaunch(request); });
        else { activationGeneration++; view.relaunch(request); }
    }

    function openRequestedOverlay() {
        if (!overlay) return;
        if (overlayRequest === 'shellSaver') overlay.openSaverRequested();
        else if (overlayRequest === 'shellCenter') overlay.openRequested();
    }
    function released(mapped) {
        activationGeneration++;
        view.recentCoverReleased();
        if (mapped) view.away = true;
        if (card.active && !mapped) {
            view.forceActiveFocus();
            view.checkUnmappedLaunch();
        }
    }
}
