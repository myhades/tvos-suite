import QtQuick 2.9
import "../design/materials"

// One low-resolution blur shared by Settings and the profile chooser.
Item {
    id: still
    width: 640; height: 360
    property url frame
    readonly property Item texture: blur.texture
    readonly property Item settingsTexture: soft
    Rectangle {
        id: picture
        anchors.fill: parent
        color: "#1c1c1c"
        Image {
            id: photo
            anchors.fill: parent
            asynchronous: true
            cache: false
            sourceSize: String(still.frame).indexOf("file:")===0 ? Qt.size(320,180) : Qt.size(-1,-1)
            source: still.frame
            fillMode: Image.PreserveAspectCrop
            clip: true
        }
    }
    MaterialBlur {
        id: blur
        anchors.fill: parent
        scene: picture
        contrast: 1; chroma: 1; lift: 0; spread: 1.15
    }
    // Settings keeps broad colour fields only. Reuse the chooser's 40 x 23 pass.
    BlurPass { id: small; inputTexture: blur.coarseTexture; textureSize: Qt.size(20,12); spread: 1.1 }
    BlurPass {
        id: soft
        readonly property bool hasFrame: photo.status === Image.Ready
        inputTexture: small; textureSize: Qt.size(40,24); up: true; spread: 1.0
    }
}
