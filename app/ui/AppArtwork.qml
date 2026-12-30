import QtQuick 2.9

Item {
    id: face
    property var app: ({})
    property bool preferLayers: false
    readonly property bool hasBanner: layers.available || (!!app.tile && banner.status !== Image.Error)
    readonly property bool hasIcon: !hasBanner && !!(app.gridIcon || app.icon) &&
                                    (nativeIcon.status !== Image.Error || nativeIcon.canRetry)
    readonly property bool ready: hasBanner ? layers.ready || banner.status === Image.Ready :
                                  hasIcon ? nativeIcon.status === Image.Ready : true
    property real light: 0
    property real radius: width*0.112
    // A pending banner or native icon still owns the tile. Only a terminal
    // failure or missing artwork should reveal the grid.
    Loader {
        anchors.fill: parent
        active: !face.hasBanner && !face.hasIcon && !!face.app.id && !face.app.folder && !face.app.gap
        sourceComponent: RoundedImage {
            appIcon: true
            loadAsync: false
            source: Ui.appPlaceholder
            radius: face.radius
            lit: face.light
        }
    }
    // Flat tiles need neither a layer repeater nor a second render target.
    Loader {
        id: layers
        anchors.fill: parent
        active: !!face.app.planes && face.app.planes.length > 0
        visible: false
        readonly property bool available: active && status !== Loader.Error && !(item && item.sourceItem.failed)
        readonly property bool ready: !!item && item.sourceItem.ready
        sourceComponent: ShaderEffectSource {
            sourceItem: IconPlanes {
                width: face.width; height: face.height
                sources: face.app.planes || []
            }
            hideSource: true
            textureSize: Qt.size(Math.round(face.width*2), Math.round(face.height*2))
        }
    }
    // Curated tile art.
    RoundedImage {
        id: banner
        appIcon: true
        alternateTexture: layers.ready ? layers.item : null
        anchors.fill: parent
        visible: face.hasBanner
        // Home waits for its artwork, so only decode the large fallback on failure.
        source: face.preferLayers && layers.available ? "" : face.app.tile || ""
        tileGradient: face.app.tileGradient || ""
        radius: face.radius
        lit: face.light
    }
    // Native webOS artwork for apps without a banner.
    IconTile {
        id: nativeIcon
        anchors.fill: parent
        visible: face.hasIcon && !face.app.gap
        // The 512px provider is an optimization. A miss can still use the original file.
        property string failedGrid: ""
        readonly property string cached: face.app.gridIcon || ""
        readonly property bool canRetry: !!cached && cached !== failedGrid && !!face.app.icon
        source: face.hasBanner ? "" : cached && cached !== failedGrid ? cached : face.app.icon || ""
        onStatusChanged: if (status === Image.Error && canRetry) Qt.callLater(retryOriginal)
        function retryOriginal() {
            if (status === Image.Error && canRetry) failedGrid = cached
        }
        color: face.app.color || '#3a3c46'
        radius: face.radius
        lit: face.light
    }
}
