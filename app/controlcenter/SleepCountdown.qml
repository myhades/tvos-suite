import QtQuick 2.9
import "../ui"

Item {
    id: card
    readonly property alias button: cancelButton
    property Item center
    readonly property bool cancelling: !center.device.minutes && center.morphing
    readonly property real p: center.detailFraction
    readonly property real blend: Math.max(0,Math.min(1,(p-.22)/.67))
    readonly property real sourceWidth: 208*center.morphSourceScale
    readonly property real sourceHeight: 96*center.morphSourceScale
    visible: center.detailName==='countdown' && (center.page==='countdown' || center.morphing)
    x: (328-sourceWidth/2)*(1-p)-24*p; y:(272-sourceHeight/2)*(1-p)
    width:sourceWidth+(480-sourceWidth)*p; height:sourceHeight+(574-sourceHeight)*p
    CenterSurface {
        anchors.fill:parent; center:card.center; motion:card.p; continuous:true; fromPill:true
        cornerProgress:card.p*card.p*(3-2*card.p)
        radius:Math.min(height/2,50+21*card.p); focusAmount:Math.max(0,1-3*card.p)
    }
    Item {
        anchors.fill:parent; opacity:card.blend
        ShaderEffect {
            anchors.horizontalCenter:parent.horizontalCenter
            y:32*card.p; width:392*Math.max(0,card.p); height:width
            property real fraction: card.center.device.deadline && card.center.device.minutes ?
                Math.min(1,card.center.device.seconds/(60*card.center.device.minutes)) : card.cancelling ? card.center.lastFraction : 1
            property real aa: 1/Math.max(1,width*card.center.viewportScale)
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform highp float fraction;
                uniform highp float aa;
                uniform lowp float qt_Opacity;
                void main() {
                    highp vec2 q=qt_TexCoord0-0.5;
                    highp float edge=abs(length(q)-0.480)-0.019;
                    highp float shape=1.0-smoothstep(-aa,aa,edge);
                    highp float turn=fract(atan(q.x,-q.y)/6.2831853+1.0);
                    lowp float bright=step(turn,fraction);
                    gl_FragColor=mix(vec4(.24,.26,.26,.52),vec4(0.,.855,.765,1.),bright)*shape*qt_Opacity;
                }"
            CenterText {
                anchors.centerIn:parent; anchors.verticalCenterOffset:-17
                center:card.center; motion:card.p; opacity:.72
                font:card.center.device.deadline || card.cancelling ? Style.timerDigits : Style.timerActive
                text:card.cancelling ? card.center.lastCountdown : card.center.device.deadline ? card.center.device.timerText : Ui.text('Timer Active')
            }
            Row {
                anchors.horizontalCenter:parent.horizontalCenter; anchors.verticalCenter:parent.verticalCenter
                anchors.verticalCenterOffset:45; spacing:8
                visible:!!card.center.device.deadline || (card.cancelling && !!card.center.lastEndTime)
                SymbolIcon { glyph:'power'; width:30; height:30; opacity:.7 }
                CenterText { center:card.center; motion:card.p; font: Style.face(26, Font.Normal); text:card.cancelling ? card.center.lastEndTime : card.center.endTimeText }
            }
        }
        CenterButton {
            id: cancelButton
            anchors.horizontalCenter:parent.horizontalCenter; y:472*card.p
            width:432; height:80; layout:'center'; nested:1; center:card.center; motion:card.p
            label:Ui.text('Cancel Timer'); selected:card.center.page==='countdown' && card.center.row===0
            interactive:card.center.opened && card.center.page==='countdown' && !card.center.morphing
            onPointed:card.center.row=0
            onActivated:card.center.activate()
        }
    }
}
