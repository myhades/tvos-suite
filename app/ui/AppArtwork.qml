import QtQuick 2.9

Item {
    id: face
    property var app: ({})
    readonly property bool hasBanner: !!app.tile && (planes.ready || banner.status !== Image.Error)
    readonly property bool hasIcon: !hasBanner && !!app.icon && nativeIcon.status !== Image.Error
    readonly property bool ready: hasBanner ? planes.ready || banner.status === Image.Ready :
                                  hasIcon ? nativeIcon.status === Image.Ready : true
    property real light: 0
    property real radius: width*0.112
    IconPlanes {
        id: planes
        anchors.fill: parent
        sources: face.app.planes || []
    }
    ShaderEffectSource {
        id: planeTexture
        sourceItem: planes; hideSource: true; visible: false
        textureSize: Qt.size(Math.round(face.width*2), Math.round(face.height*2))
    }
    // Curated tile art.
    RoundedImage {
        id: banner
        alternateTexture: planes.ready ? planeTexture : null
        anchors.fill: parent
        visible: face.hasBanner
        source: face.app.tile || ''
        tileGradient: face.app.tileGradient || ""
        radius: face.radius
        lit: face.light
    }
    // Native webOS artwork for apps without a banner.
    IconTile {
        id: nativeIcon
        anchors.fill: parent
        visible: face.hasIcon && !face.app.gap
        source: face.app.icon || ''
        color: face.app.color || '#3a3c46'
        radius: face.radius
        lit: face.light
    }
}
