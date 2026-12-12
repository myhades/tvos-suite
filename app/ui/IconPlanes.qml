import QtQuick 2.9

// Use the flat tile until every layer of the built-in artwork has loaded.
Item {
    id: planes
    property var sources: []
    readonly property bool ready: {
        if (!images.count || images.count !== sources.length) return false;
        for (var i = 0; i < images.count; ++i) {
            var layer = images.itemAt(i);
            if (!layer || layer.status !== Image.Ready) return false;
        }
        return true;
    }
    Repeater {
        id: images
        model: planes.sources
        delegate: Image {
            width: planes.width; height: planes.height
            source: modelData; sourceSize: Qt.size(500, 300)
            asynchronous: true; smooth: true
        }
    }
}
