import QtQuick 2.9
import "../ui"
import "CenterMotion.js" as Motion

Item {
    id: info
    property Item center
    property string name
    readonly property var modules: ({
        game: { row:5, iconX:145, iconY:63, textY:213, buttonY:324, description:'Place your controller in discovery mode.', button:'More Details' },
        accessibility: { row:6, iconX:162, iconY:65, textY:226, buttonY:366, description:'Settings you enable in Accessibility Shortcut will appear here.', button:'Settings' },
        restrictions: { row:7, iconX:158, iconY:56, textY:223, buttonY:363, description:'Set up content, purchase and other restrictions for this Apple TV.', button:'Settings' }
    })
    readonly property var item: modules[name]
    readonly property real p: center.detailFraction
    readonly property real sourceInk: !center.morphing ? 0 : center.detailEntering ?
        1-Motion.at(Motion.sourceInkOut,center.detailElapsed) : Motion.at(Motion.sourceInkIn,center.detailElapsed)
    readonly property real detailInk: !center.morphing ? 1 : center.detailEntering ?
        Motion.at(Motion.infoInkIn,center.detailElapsed) : 1-Motion.at(Motion.infoInkOut,center.detailElapsed)
    readonly property real finalHeight: item ? item.buttonY+100 : 0
    readonly property real startX: item ? center.controls[item.row].x : 0
    x: startX+(-24-startX)*p
    y: 336*(1-p)
    width:96+(480-96)*p; height:96+(finalHeight-96)*p
    scale: 1+(center.morphSourceScale-1)*(1-p)
    readonly property real motion: center.reveal+center.detailFraction
    visible: !!item && (center.page===name || (center.morphing && center.detailName===name))
    CenterSurface {
        anchors.fill:parent; center:info.center; motion:info.motion
        continuous:true; cornerProgress:info.p*info.p*(3-2*info.p)
        radius:Math.min(width/2,height/2,48+23*cornerProgress)
        focusAmount:Math.max(0,1-info.p*2.2)
    }
    CenterGlyph {
        id: originalMark
        anchors.centerIn:parent
        glyph: info.visible ? info.name : ''
        opacity:info.sourceInk; scale:1+info.p
        layer.enabled:true; layer.smooth:true
        layer.textureSize: info.center.layerSize(width,height,1.5)
        layer.effect:CenterInk {center:info.center; sampleItem:originalMark; motion:info.motion; emphasis:1}
    }
    Item {
        id: content
        width:480; height:info.finalHeight
        anchors.centerIn:parent
        scale:info.width/480
        opacity:info.detailInk
        CenterGlyph {
            id: mark
            x:info.item ? info.item.iconX : 0; y:info.item ? info.item.iconY : 0
            glyph:info.visible ? info.name+'-large' : ''
            layer.enabled:true; layer.smooth:true
            layer.textureSize: info.center.layerSize(width,height,1.5)
            layer.effect:CenterInk {center:info.center; sampleItem:mark; motion:info.motion}
        }
        CenterText {
            center:info.center; motion:info.motion
            x:56; width:368; y:info.item ? info.item.textY : 0
            text:info.item ? Ui.text(info.item.description) : ''
            font.pixelSize:26; font.weight:Font.Medium; color:'white'
            wrapMode:Text.WordWrap; horizontalAlignment:Text.AlignHCenter
        }
        CenterButton {
            x:24; y:info.item ? info.item.buttonY : 0
            width:432; height:80; layout:'center'
            center:info.center; motion:info.motion; label:info.item ? Ui.text(info.item.button) : ''
            selected:info.visible && center.row===0; onPointed:center.row=0
        }
    }
}
