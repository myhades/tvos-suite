import QtQuick 2.9
import "../data"
import "../ui"
import "../profiles/Profiles.js" as Profiles
import "../data/Catalog.js" as Catalog
import "../data/Store.js" as Store

// Start Qt's image reader before Launcher.qml is loaded. These invisible
// requests only pin decoded pixels until the real tiles take ownership.
Item {
    id: startup
    visible: false
    property var index: null
    property var requests: []
    readonly property alias customIcons: custom.icons
    property alias cacheTiles: custom.cacheTiles
    // Resolve overrides alongside the setup marker, before choosing layers.
    CustomIcons { id: custom; folder: String(Ui.customFolder) + "apps" }

    function readLocal(url) {
        var request = new XMLHttpRequest();
        request.open("GET", url, false);
        request.send();
        return request.responseText;
    }
    function prepare(params) {
        try {
            var prefs = Store.get("prefs", {}) || {};
            // The chosen profile owns the layout. Leave inventory and tile decoding to Home.
            if (Profiles.startsWithPicker(params || {}, prefs)) return;
            var root = Qt.resolvedUrl("../../assets/icon-packs/").toString();
            var pack = JSON.parse(readLocal(root + "index.json"));
            if (pack.schemaVersion !== 1 || !pack.apps) return;
            var text = readLocal(Catalog.dataUrl("apps.json"));
            var installed = Catalog.inventory(text);
            if (!installed) return;
            var preparingAt = Store.analyticsMode() !== "off" ? Date.now() : 0;
            // arrange() records new apps. Only Home may commit that change.
            var state = {order: Store.get("order", []), hidden: Store.get("hidden", []),
                         seen: Object.assign({}, Store.get("seen", {}))};
            custom.refresh();
            var layout = Catalog.arrange(installed, state, [Catalog.OWN_ID], {
                storeIcons: prefs.storeIcons !== false, sources: Store.get("inputInventory", []),
                sourcePrefs: prefs.sources, folders: prefs.folders, customIcons: custom.icons,
                uiRoot: Qt.resolvedUrl("../../assets/ui/").toString(), artworkRoot: root,
                layers: prefs.layeredArtwork === false ? null : pack.apps
            });
            var files = [];
            function pin(app) {
                if (app.folder) {
                    (app.members || []).slice(0, 9).forEach(pin);
                } else if (app.planes && app.planes.length) {
                    app.planes.forEach(function(url) { files.push({url:url}); });
                } else if (app.tile) files.push({url:app.tile, banner:true});
                else if (app.icon) files.push({url:app.gridIcon || app.icon, nativeIcon:true});
            }
            // Decode the next row too, without constructing its QML tree.
            // A Down press can expose that artwork during the entrance.
            layout.apps.slice(0, 3 * Catalog.COLS).forEach(pin);
            // Pass the exact arrangement to the real model. The directory
            // watcher may still replace custom.icons while the loader runs.
            index = {preparingAt:preparingAt, arrangedAt:preparingAt ? Date.now() : 0, pack:pack.apps, installed:installed, text:text,
                     icons:custom.icons, layout:layout, seen:state.seen};
            requests = files;
        } catch (e) {
            // Missing or incomplete files use Home's normal asynchronous readers.
            release();
        }
    }
    function release() { requests = []; index = null; }

    Repeater {
        model: startup.requests
        // Match IconPlanes, RoundedImage and IconTile cache keys exactly.
        Image {
            asynchronous: true
            sourceSize: modelData.nativeIcon ? Qt.size(512,512) : Qt.size(500,300)
            fillMode: modelData.banner ? Image.PreserveAspectCrop : Image.Stretch
            source: modelData.url
        }
    }
}
