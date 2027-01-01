import QtQuick 2.9
import QtQml.Models 2.2
import Qt.labs.folderlistmodel 2.1

Item {
    id: library
    property alias folder: apps.folder
    property var icons: ({})
    property bool cacheTiles: false
    onCacheTilesChanged: Qt.callLater(refresh)
    FolderListModel {
        id: apps
        showFiles: false
        showDotAndDotDot: false
    }
    Instantiator {
        id: folders
        model: apps
        delegate: FolderListModel {
            readonly property string appId: model.fileName
            folder: model.fileURL
            showDirs: false
            nameFilters: ["icon.*", "background.*"]
            onCountChanged: Qt.callLater(library.refresh)
            onDataChanged: Qt.callLater(library.refresh)
        }
        onObjectAdded: Qt.callLater(library.refresh)
        onObjectRemoved: Qt.callLater(library.refresh)
    }
    function refresh() {
        var next = {};
        for (var i = 0; i < folders.count; ++i) {
            var files = folders.objectAt(i);
            if (!files || !/^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$/.test(files.appId)) continue;
            var entry = {};
            for (var j = 0; j < files.count; ++j) {
                var name = files.get(j, "fileName"), match = /^(icon|background)\.(png|jpe?g|webp)$/i.exec(name);
                if (!match) continue;
                var field = match[1];
                if (entry[field] && match[2].toLowerCase() !== "png") continue;
                entry[field] = String(files.get(j, "fileURL"));
                entry[field + "Stamp"] = Number(files.get(j, "fileModified")) + "-" + files.get(j, "fileSize");
                if (cacheTiles && field === "icon" && match[2].toLowerCase() === "png")
                    entry.tile = "image://suite-tiles/" + files.appId + "/" + name;
            }
            if (entry.icon || entry.background) next[files.appId] = entry;
        }
        if (JSON.stringify(icons) !== JSON.stringify(next)) icons = next;
    }
}
