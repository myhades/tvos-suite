import QtQuick 2.9
import "../design/materials/BackdropRegion.js" as Region

Item {
    id: sampled
    property Item scene
    property int fieldColumns: Region.columns
    // Let Qt track scene dirtiness unless emulating the external sampler.
    property bool holdSample: false
    property int sampleInterval: 0
    property bool fullHeight: false
    visible: false; width: 1920; height: fullHeight ? Region.field.height : Region.compactHeight

    ShaderEffectSource {
        id: plane
        sourceItem: sampled.scene
        sourceRect: Qt.rect(Region.field.x, 0, Region.field.width, 1080)
        textureSize: Qt.size(Region.capture.width, 720)
        visible: false; smooth: true; live: !sampled.holdSample && sampled.sampleInterval <= 0
    }
    OverlayPlan { id: taps; source: plane; columns: sampled.fieldColumns; height: sampled.height*width/Region.field.width }
    ShaderEffectSource {
        id: patch
        x: Region.field.x; width: Region.field.width; height: sampled.height
        sourceItem: taps; textureSize: Qt.size(taps.width,taps.height)
        smooth: true; live: !sampled.holdSample && sampled.sampleInterval <= 0
    }
    function capture() { plane.scheduleUpdate(); patch.scheduleUpdate(); }
    Timer { interval: sampled.sampleInterval; running: sampled.sampleInterval > 0 && !!sampled.scene; repeat: true; onTriggered: sampled.capture() }
    onSceneChanged: if (scene && (holdSample || sampleInterval > 0)) capture()
}
