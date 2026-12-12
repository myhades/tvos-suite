import QtQuick 2.9
import Qt.labs.folderlistmodel 2.1

FolderListModel {
    id: files
    property var icons: ({})
    showDirs: false
    nameFilters: ["*.png","*.jpg","*.jpeg","*.webp"]
    function refresh() {
        var next = {};
        for (var i = 0; i < count; ++i) {
            var name = get(i, 'fileName'), match = /^([\w.-]+?)(\.background)?\.(png|jpe?g|webp)$/i.exec(name);
            if (!match) continue;
            var entry = next[match[1]] || {};
            entry[match[2] ? 'background' : 'icon'] = String(get(i, 'fileURL'));
            next[match[1]] = entry;
        }
        icons = next;
    }
    onCountChanged: Qt.callLater(refresh)
    onDataChanged: Qt.callLater(refresh)
}
