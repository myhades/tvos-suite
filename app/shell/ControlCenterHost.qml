import QtQuick 2.9

Loader {
    id: host
    property Item localSurface
    property var externalWindow
    readonly property bool external: !!externalWindow && externalWindow.centerVisible
    readonly property bool opened: !!item && item.opened
    readonly property bool blocking: !!item && item.blocking
    property bool powerPending: false
    property string pendingDestination: ""
    signal unavailable()
    property bool failed: false
    signal standbySelected()
    signal destinationSelected(string destination, bool fromExternal)

    // Keep an idle panel in the window that will host the next gesture.
    // Moving a live tree between scene graphs invalidates its GPU resources.
    property bool away: false
    parent: external || (away && externalWindow && !requested && !blocking)
            ? externalWindow.controls : localSurface
    anchors.fill: parent
    z: 100
    // Keep the prepared controls. Drop transient content while the panel is
    // still in its current window, before the external surface is hidden.
    property bool priming: false
    property bool finishDuringStartup: false
    property bool requested: false
    active: requested || priming
    asynchronous: !requested && !finishDuringStartup
    function prime() { if (!active && !failed) priming=true; }
    function prepare() {
        if (failed) { unavailable(); return; }
        requested=true;
        priming=false;
    }
    function discard() {
        if (blocking) return;
        if (item) {
            item.releaseSession();
            priming=true;
        }
        requested=false;
    }
    function open() {
        prepare();
        if (item) item.open();
    }
    function dismiss() { if (item) item.dismiss(); }
    function navigate(key, back, okay, repeat, released) { if (item) item.navigate(key, back, okay, repeat, released); }
    function selectDestination(destination) {
        pendingDestination = destination;
        dismiss();
    }

    onStatusChanged: if (status===Loader.Error) {
        failed=true;
        var notify=requested || external;
        requested=false; priming=false;
        pendingDestination=""; powerPending=false;
        if (notify) Qt.callLater(host.unavailable);
    }
    onBlockingChanged: if (!blocking) Qt.callLater(finishDismissal)
    function finishDismissal() {
        if (!requested || blocking || (external && externalWindow.waitingForFrame)) return;
        var fromExternal = external, destination = pendingDestination;
        pendingDestination = "";
        discard();
        if (fromExternal) externalWindow.hide();
        if (powerPending) {
            powerPending = false;
            standbySelected();
        } else if (destination) destinationSelected(destination, fromExternal);
    }
}
