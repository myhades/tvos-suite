import QtQuick 2.9
import "../ui"
import "CenterMotion.js" as Motion

Item {
    id: info
    property Item center
    property string name
    readonly property bool turnOff: name==="restrictions" && center.restrictionsEnabled
    function buttonAt(index) { return list ? actions.itemAt(index) : turnOff && !index ? offButton : settingsButton; }
    readonly property var modules: ({
        game: { row:5, iconX:145, iconY:63, textCenter:247, buttonY:323, description:'Place your controller in discovery mode.', button:'More Details' },
        accessibility: { row:6, iconX:162, iconY:66, textCenter:274, buttonY:365, description:'Adjust how text and controls appear in Accessibility settings.', button:'Settings' },
        restrictions: { row:7, iconX:159, iconY:56, textCenter:271, buttonY:362, description:'Set up parental controls to limit what can be watched on this TV.', button:'Settings' }
    })
    readonly property var item: modules[name]
    GlyphWarmup {
        request: !info.center.morphing && info.modules[info.center.focusedControl] ? info.center.focusedControl : ''
        onPrepare: {
            var detail = info.modules[request]
            add(Ui.text(detail.description), Style.centerDescription)
            add(Ui.text(detail.button), Style.centerAction)
            begin()
        }
    }
    readonly property real p: center.detailFraction
    readonly property real sourceInk: !center.morphing ? 0 : center.detailEntering ?
        1-Motion.at(Motion.sourceInkOut,center.detailElapsed) : Motion.at(Motion.sourceInkIn,center.detailElapsed)
    readonly property real detailInk: !center.morphing ? 1 : center.detailEntering ?
        Motion.at(Motion.infoInkIn,center.detailElapsed) : 1-Motion.at(Motion.infoInkOut,center.detailElapsed)
    readonly property var shortcuts: name==="accessibility" ? Accessibility.shortcuts : []
    readonly property bool list: shortcuts.length > 0
    readonly property real inset: list && !Accessibility.opaque ? 0 : 24
    readonly property real actionY: item ? item.buttonY-(turnOff ? 32 : 0) : 0
    readonly property real finalHeight: list ? 2*inset + (shortcuts.length+1)*90-10 : item ? actionY+100+(turnOff ? 90 : 0) : 0
    readonly property real startX: item ? center.controls[item.row].x : 0
    x: startX+(-inset-startX)*p
    y: 336*(1-p)
    width:96+(432+2*inset-96)*p; height:96+(finalHeight-96)*p
    scale: 1+(center.morphSourceScale-1)*(1-p)
    readonly property real motion: center.reveal+center.detailFraction
    visible: !!item && (center.page===name || (center.morphing && center.detailName===name))
    CenterSurface {
        anchors.fill:parent; center:info.center; motion:info.motion
        // With transparency enabled only the separate shortcut pills remain.
        opacity: info.list && !Accessibility.opaque ? 1-info.detailInk : 1
        shortcut: info.list
        continuous:true; cornerProgress:info.p*info.p*(3-2*info.p)
        radius:Math.min(width/2,height/2,48+23*cornerProgress)
        focusAmount:Math.max(0,1-info.p*2.2)
    }
    SymbolIcon {
        id: originalMark
        profile: "controls"
        anchors.centerIn:parent
        glyph: info.visible ? info.name : ''
        opacity:info.sourceInk; scale:1+info.p
        ink:info.turnOff ? "#ff9230" : "white"
        layer.enabled:!info.turnOff; layer.smooth:true
        layer.textureSize: info.center.layerSize(width,height,1.5)
        layer.effect:CenterInk {center:info.center; sampleItem:originalMark; motion:info.motion; emphasis:1}
    }
    Item {
        id: content
        width:432+2*info.inset; height:info.finalHeight
        anchors.centerIn:parent
        scale:info.width/width
        opacity:info.detailInk
        SymbolIcon {
            id: mark
            visible: !info.shortcuts.length
            x:info.item ? info.item.iconX : 0; y:info.item ? info.item.iconY : 0
            glyph:info.visible ? info.name+'-large' : ''
            layer.enabled:true; layer.smooth:true
            layer.textureSize: info.center.layerSize(width,height,1.5)
            layer.effect:CenterInk {center:info.center; sampleItem:mark; motion:info.motion}
        }
        CenterText {
            visible: !info.shortcuts.length
            center:info.center; motion:info.motion
            anchors.horizontalCenter: parent.horizontalCenter
            width:336; y:info.item ? Math.round((info.turnOff ? 257 : info.item.textCenter)-height/2) : 0
            lineHeightMode: Text.FixedHeight; lineHeight:30
            text:info.turnOff ? Ui.text("Restrictions are turned on for this TV.") : info.item ? Ui.text(info.item.description) : ''
            font:Style.centerDescription; color:'white'
            wrapMode:Text.WordWrap; horizontalAlignment:Text.AlignHCenter
        }
        Repeater {
            id: actions
            model: info.list ? info.shortcuts.length+1 : 0
            CenterButton {
                x:info.inset; y:info.inset + index*90; width:432; height:80
                center:info.center; motion:info.motion; layout:"list"
                shortcut: true
                readonly property var feature: Accessibility.feature(info.shortcuts[index])
                glyph: feature ? feature.glyph : "ax-settings"
                label: Ui.text(feature ? feature.label : "Go to Settings")
                trailingLabel: feature ? Ui.text(Accessibility.options[feature.key] ? "On" : "Off") : ""
                selected: info.visible && center.row===index
                interactive: info.visible && !center.morphing && center.opened
                onPointed: center.row=index
                onActivated: { center.row=index; center.activate(); }
            }
        }
        CenterButton {
            id: offButton
            visible:info.turnOff
            x:24; y:info.actionY; insetAction:true
            width:432; height:80; layout:"center"
            center:info.center; motion:info.motion; label:Ui.text("Turn Off")
            interactive:visible && info.visible && !center.morphing && center.opened
            selected:visible && center.row===0; onPointed:center.row=0
            onActivated:center.activate()
        }
        CenterButton {
            id: settingsButton
            visible: !info.list
            x:24; y:info.actionY+(info.turnOff ? 90 : 0); insetAction:info.turnOff
            width:432; height:80; layout:'center'
            center:info.center; motion:info.motion; label:info.item ? Ui.text(info.item.button) : ''
            interactive: info.visible && !center.morphing && center.opened
            selected:visible && center.row===(info.turnOff ? 1 : 0); onPointed:center.row=info.turnOff ? 1 : 0
            onActivated:center.activate()
        }
    }
}
