import QtQuick 2.9

// Track delegate creation separately. count can change before itemAt is valid.
Item {
    id: planes
    property var sources: []
    property int built: 0
    readonly property bool failed: {
        if (built !== sources.length) return false;
        for (var i = 0; i < built; ++i) {
            var layer = images.itemAt(i);
            if (layer && (layer.status === Image.Error || layer.status === Image.Null)) return true;
        }
        return false;
    }
    readonly property bool ready: {
        if (!built || built !== sources.length) return false;
        for (var i = 0; i < images.count; ++i) {
            var layer = images.itemAt(i);
            if (!layer || layer.status !== Image.Ready) return false;
        }
        return true;
    }
    Repeater {
        id: images
        onItemAdded: planes.built++
        onItemRemoved: planes.built--
        // Inventory and input changes can supply a new array with exactly
        // the same URLs. Keep the existing Image objects and their textures.
        model: planes.sources.length
        delegate: Image {
            width: planes.width; height: planes.height
            source: planes.sources[index] || ""
            sourceSize: Qt.size(Math.max(500, Math.round(planes.width * 2)),
                                Math.max(300, Math.round(planes.height * 2)))
            asynchronous: true; smooth: true
        }
    }
}
