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
    signal standbySelected()
    signal destinationSelected(string destination, bool fromExternal)

    parent: external ? externalWindow.controls : localSurface
    anchors.fill: parent
    z: 100
    active: false

    function open() { if (active && item) item.open(); else active = true; }
    function dismiss() { if (item) item.dismiss(); }
    function navigate(key, back, okay, repeat, released) { if (item) item.navigate(key, back, okay, repeat, released); }
    function selectDestination(destination) {
        pendingDestination = destination;
        dismiss();
    }

    onLoaded: if (!external || !externalWindow.waitingForFrame) item.open()
    onBlockingChanged: if (!blocking) Qt.callLater(finishDismissal)
    function finishDismissal() {
        if (!active || blocking || (external && externalWindow.waitingForFrame)) return;
        var fromExternal = external, destination = pendingDestination;
        pendingDestination = "";
        active = false;
        if (fromExternal) externalWindow.hide();
        if (powerPending) {
            powerPending = false;
            standbySelected();
        } else if (destination) destinationSelected(destination, fromExternal);
    }
}
