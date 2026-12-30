import QtQuick 2.9
import Qt.labs.folderlistmodel 2.1

FolderListModel {
    id: files
    property var icons: ({})
    property bool cacheTiles: false
    onCacheTilesChanged: Qt.callLater(refresh)
    showDirs: false
    nameFilters: ["*.png","*.jpg","*.jpeg","*.webp"]
    function refresh() {
        var next = {};
        for (var i = 0; i < count; ++i) {
            var name = get(i, 'fileName'), match = /^([\w.-]+?)(\.background)?\.(png|jpe?g|webp)$/i.exec(name);
            if (!match) continue;
            var entry = next[match[1]] || {};
            entry[match[2] ? 'background' : 'icon'] = String(get(i, 'fileURL'));
            // Only 512px tile consumers use the provider. Keep the original
            // URL for settings, metadata and unrestricted artwork requests.
            if (cacheTiles && !match[2] && /^[a-z0-9._-]+\.png$/i.test(name))
                entry.tile = "image://suite-tiles/" + name;
            next[match[1]] = entry;
        }
        if (JSON.stringify(icons) !== JSON.stringify(next)) icons = next;
    }
    onCountChanged: Qt.callLater(refresh)
    onDataChanged: Qt.callLater(refresh)
}
