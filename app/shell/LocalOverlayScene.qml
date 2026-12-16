import QtQuick 2.9
import "../design/materials/BackdropRegion.js" as Region

Item {
    id: sampled
    property Item scene
    property int fieldColumns: Region.columns
    property int sampleInterval: Region.interval
    property bool fullHeight: false
    visible: false; width: 1920; height: fullHeight ? Region.field.height : Region.compactHeight

    ShaderEffectSource {
        id: plane
        sourceItem: sampled.scene
        sourceRect: Qt.rect(Region.field.x, 0, Region.field.width, 1080)
        textureSize: Qt.size(Region.capture.width, 720)
        visible: false; smooth: true; live: false
    }
    OverlayPlan { id: taps; source: plane; columns: sampled.fieldColumns; height: sampled.height*width/Region.field.width }
    ShaderEffectSource {
        id: patch
        x: Region.field.x; width: Region.field.width; height: sampled.height
        sourceItem: taps; textureSize: Qt.size(taps.width,taps.height)
        smooth: true; live: false
    }
    function capture() { plane.scheduleUpdate(); patch.scheduleUpdate(); }
    Timer { interval: sampled.sampleInterval; running: true; repeat: true; onTriggered: sampled.capture() }
    Component.onCompleted: capture()
}
