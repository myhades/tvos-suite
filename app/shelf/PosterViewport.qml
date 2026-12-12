import QtQuick 2.9

// Keep the text, buttons and artwork on the same side of a moving page boundary.
Item {
    id: viewport
    property var pictureLayer: null
    readonly property bool paging: !!pictureLayer && pictureLayer.paging
    default property alias contents: plane.data

    x: pictureLayer ? pictureLayer.clipLeft : 0
    width: pictureLayer ? pictureLayer.clipRight - x : 1920
    clip: paging
    visible: !!pictureLayer && pictureLayer.visible

    Item {
        id: plane
        x: (viewport.pictureLayer ? viewport.pictureLayer.offset : 0) - viewport.x
        width: 1920; height: viewport.height
    }
}
