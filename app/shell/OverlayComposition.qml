import QtQuick 2.9
import "../design/materials/BackdropRegion.js" as Region

Item {
    id: shell
    property Item controls
    property bool waitingForFrame: false
    property bool sparseHud: false
    property bool fullFrame: false
    property int pulse: -1
    readonly property alias frontTexture: rightSide
    function prepare(ticket, columns, feed) {
        planItem.columns=columns;
        frozenPlan.scheduleUpdate();
        if (!frozenPlan.grabToImage(function(result) {
            feed.submitPlan(ticket,result.image);
        },Region.grid(columns))) {
            feed.discardPlan(ticket);
        }
    }
    OverlayPlan { id: planItem; source:rightSide }
    ShaderEffectSource {
        id: frozenPlan
        width:planItem.width; height:planItem.height; textureSize:Qt.size(width,height)
        sourceItem:planItem; hideSource:true; live:false; smooth:false; visible:false
    }
    // The left side contains only the dim gradient. Reuse its real opacity
    // and animation from the control center without rasterizing a full-screen layer.
    ShaderEffectSource {
        visible: !shell.waitingForFrame
        sourceItem: shell.controls; hideSource: true
        sourceRect: Qt.rect(0, 0, shell.fullFrame ? Region.field.x : 1, 1080)
        textureSize: shell.fullFrame ? Qt.size(Region.field.x,1080) : Qt.size(1,180)
        width: Region.field.x; height: 1080; smooth: true
    }
    ShaderEffectSource {
        id: rightSide
        visible: false; hideSource: true; sourceItem: shell.controls
        sourceRect: Qt.rect(Region.field.x, 0, Region.field.width, 1080); textureSize: Qt.size(Region.field.width, 1080)
    }
    // Build the panel texture in this window while the first sample is pending.
    // The final pass stays transparent until the session starts its reveal.
    OverlayProbe {
        preparing: shell.waitingForFrame
        x: Region.field.x; width: Region.field.width; height: 1080
        source: rightSide
        sparseHud: shell.sparseHud || shell.fullFrame
        phase: shell.pulse
    }
}
