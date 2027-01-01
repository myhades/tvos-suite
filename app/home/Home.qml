import QtQuick 2.9
import "../ui"

// The local stage owns Settings and the transition shared with the switcher.
// Keep this host light when a background request only needs the external panel.
Item {
    id: desktop
    anchors.fill: parent
    enabled: !controlCenter.blocking && !appMotion.drawsCard
    scale: appMotion.homeZoom * (saver.origin === 'settings' ||
           (saver.origin === 'surface' && !recentTasks.visible) ? saver.backdropZoom : 1)
    readonly property alias motion: appMotion
    readonly property alias menuLayer: menuScene
    readonly property alias scene: launcherScene
    readonly property alias gridLayer: homeScene
    readonly property alias folderSurface: folderLayer
    readonly property alias settingsLoader: settingsHost
    readonly property alias legal: legalLoader
    readonly property alias fade: settingsFade
    readonly property alias screen: content.item

    property alias previewFrames: appMotion.previewFrames

    AppTransition {
        id: appMotion; parent: desktop.parent; anchors.fill: parent; z: 72
        prepared: warmup.finished && session.preload
        scale: session.previewReturn && saver.external ? saver.backdropZoom : 1
        cover: session.launchCover
        homeScene: launcherScene
        homeBackdropLayer: appLaunchFrost
        resolveReturnTarget: function(id, local, posterKey) {
            return (posterKey && session.posterTarget(id, posterKey)) || session.returnTarget(id, local);
        }
        lightAppearance: session.lightWall
        onExternalTransitionStarted: navigationFeedback.applicationStep(entering)
        onTapped: if (session.away && covered && session.previewReturn) session.previewReturn()
    }

    Item {
        id: menuScene
        parent: desktop
        anchors.fill: parent
        visible: !settings.open || appMotion.localCard
        Item {
            id: launcherScene; anchors.fill: parent
            // On a return without an icon the entire page moves as one surface.
            // Keep the zoom outside the layer so the same full-size pixels can be reused.
            layer.enabled: appMotion.phase === 'closing' && appMotion.untargeted && !appMotion.destination
            layer.smooth: true
            Item { id: homeScene; anchors.fill: parent; enabled: !folderGrid.blocking && !session.renameAfterMenu }
            Item { id: folderLayer; anchors.fill: parent; z: 1 }
        }
        Item { id: appLaunchFrost; anchors.fill: parent; z: 0.5 }
        MouseArea {
            anchors.fill: parent; z: 1
            visible: appMenu.shown || (session.restoringMenuFocus && appMenu.visible)
            acceptedButtons: Qt.AllButtons
            onClicked: if (appMenu.shown) session.closeMenu(true)
            onWheel: wheel.accepted = true
        }
    }

    Loader {
        id: content
        anchors.fill: parent
        // Never unload a live scene when a later remote command arrives.
        asynchronous: session.pickerFirst
        active: !session.panelOnly && !session.deferHome
        source: "HomeSurface.qml"
        onLoaded: if (session.sessionReady) item.initialize()
    }

    Loader {
        id: settingsHost
        anchors.fill: parent
        parent: desktop; z: appMotion.localCard || !settings.open && recentTasks.visible ? -1 : 2
        asynchronous: true
        active: session.preload || !asynchronous
        source: "HomeSettings.qml"
        onLoaded: if (session.coveredStartup) item.prepareRoot(item.catalog.pageFor('top'))
        function ensure() {
            if (session.observer) session.observer.use("settingsLoad",!!item);
            if (!item) asynchronous = false;
            if (!item) session.reportFailure(Ui.text("Settings"), {});
            return !!item;
        }
    }
    TimedBlend { id: settingsFade; active: settings.open; inMs: 250; outMs: 300 }

    Loader {
        id: legalLoader
        parent: desktop
        anchors.fill: parent
        z: 2.5
        active: false
        visible: active
        source: "../settings/LegalReader.qml"
        onLoaded: {
            item.scene = settingsView;
            item.light = Qt.binding(function() { return session.lightWall; });
            item.finished.connect(function() { legalLoader.active = false; });
        }
    }
}
