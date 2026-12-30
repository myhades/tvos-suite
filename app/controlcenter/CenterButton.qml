import QtQuick 2.9
import "../ui"
import "../design/materials"
import "CenterMotion.js" as Motion

CenterFocus {
    id: button
    property bool shortcut: false
    property bool insetAction: false
    readonly property bool restrictionAccent: glyph==="restrictions" && center.restrictionsEnabled
    property string glyph
    Accessible.name: [label, subtitle, trailingLabel].filter(Boolean).join("   ")
    property string label
    property string subtitle
    property real checkLevel: 0
    property real checkOpacity: 0
    property bool connecting: false
    property string trailingLabel
    property real layoutWidth: width
    property real inkOpacity: 1
    property real timerAccent: 0
    property string layout: 'row'
    property real motion
    property size inkExtent: Qt.size(width,height)
    property real nested: 0
    property real rimVisibility: 1
    property bool interactive: true
    signal pointed()
    signal activated()
    restingFocus: (layout==='list' || layout==='center') ? 1.025 : 1.05
    pressed: !fixedFocus && selected && (center.confirmHeld || (pointer.pressed && pointer.containsMouse))
    Rectangle {
        anchors.fill:parent
        visible:button.insetAction
        radius:button.radius
        color:Qt.rgba(.96*button.emphasis,.96*button.emphasis,.96*button.emphasis,
                      Accessibility.opaque ? 1 : .78+.22*button.emphasis)
    }
    CenterSurface {
        visible:!button.insetAction
        anchors.fill: parent
        center: button.center; radius: button.radius; continuous: button.layout==='power'; motion: button.motion + button.scale
        shortcut: button.shortcut
        powerRim: button.layout === 'power'
        focusAmount: button.emphasis; nested: button.nested; rimVisibility: button.rimVisibility
    }
    Item {
        id: content
        anchors.fill: parent
        opacity: button.inkOpacity * (button.shortcut && Accessibility.opaque && !Accessibility.contrast ? .75+.25*button.emphasis : 1)
        layer.enabled: true; layer.smooth: true
        layer.textureSize: button.center.layerSize(button.inkExtent.width,button.inkExtent.height,1.5)
        layer.effect: CenterInk { center: button.center; sampleItem: content; motion: button.motion+button.scale; emphasis: button.emphasis }
        SymbolIcon {
            id: mark
            profile: button.layout === "list" ? "outputs" : "controls"
            // Do not pass native colors through the neutral glass ink shader.
            parent: original || button.restrictionAccent ? button : content
            ink:button.restrictionAccent ? "#ff9230" : "white"
            visible: !!button.glyph && button.glyph!=='moon'
            opacity: 1-button.timerAccent
            glyph: button.glyph
            x: button.layout === 'power' || button.layout === 'round' ? (parent.width-width)/2 :
               (button.shortcut ? 40 : 48)-width/2
            y: button.layout === 'power' ? 40 : (parent.height-height)/2
        }
        Item {
            id: labelBox
            visible: !!button.label
            x: button.layout === 'power' || button.layout === 'center' ? 7 : button.shortcut ? 80 : button.glyph ? (button.layout==='list' ? 96 : 86) : 31
            y: button.layout === 'power' ? 145 : button.subtitle ? parent.height/2 - 28 : 0
            readonly property real endInset: accessory.visible ? accessory.width+(button.shortcut ? 29 : 38) : button.checkOpacity > 0 ? 69 :
                                              (button.layout === 'power' || button.layout === 'center') ? 7 : 12
            width: Math.max(0,parent.width-x-endInset)
            height: button.layout === 'power' ? 57 : button.subtitle ? 28 : parent.height
            // Reveal a long route name without rewrapping or moving its ellipsis.
            clip: button.layoutWidth>button.width
            UiText {
                id: caption
                width: Math.max(0,button.layoutWidth-labelBox.x-labelBox.endInset)
                height: parent.height
                text: button.label
                textFormat: Text.PlainText
                horizontalAlignment: button.layout === 'power' || button.layout === 'center' ? Text.AlignHCenter : Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                font: button.layout === 'center' ? Style.centerAction :
                      button.layout !== 'list' ? Style.centerGrid :
                      button.shortcut || button.checkOpacity > 0 ? Style.centerRoute : Style.centerList
                color: "white"
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                maximumLineCount: button.checkOpacity>0 ? 1 : 2
            }
        }
        UiText {
            visible: !!button.subtitle
            x: labelBox.x; y: labelBox.y + labelBox.height
            width: caption.width; height: 28
            text: button.subtitle
            textFormat: Text.PlainText
            font: caption.font
            color: "white"; opacity: .55
            verticalAlignment: Text.AlignVCenter
            maximumLineCount: 1; elide: Text.ElideRight
        }
        UiText {
            id: accessory
            visible: !!text
            anchors.right: parent.right; anchors.rightMargin: 25; anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width/2)
            text: button.trailingLabel; elide: Text.ElideRight
            font: button.shortcut ? Style.centerRoute : Style.centerList; color: "white"
            readonly property real restingInk: !Accessibility.opaque ? 1 : Accessibility.contrast ? .62 : .72
            opacity: button.shortcut ? restingInk+(.52-restingInk)*button.emphasis : 1
        }
    }
    ShaderEffect {
        visible:button.timerAccent>0; opacity:button.timerAccent*button.inkOpacity
        x:mark.x; y:mark.y; width:mark.width; height:mark.height
        property real fraction:button.center.device.minutes && button.center.device.deadline ?
                                   button.center.device.seconds/(60*button.center.device.minutes) : 1
        property real aa:1/Math.max(1,width*button.center.viewportScale)
        fragmentShader:"varying highp vec2 qt_TexCoord0; uniform highp float fraction; uniform highp float aa;
            uniform lowp float qt_Opacity;
            void main(){
                highp vec2 p=qt_TexCoord0-.5;
                highp float ring=abs(length(p)-.424)-.051;
                highp float angle=6.2831853*(1.-fraction);
                highp vec2 hand=mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
                highp float needle=max(abs(hand.x)-max(.014,.069+.17*hand.y),max(-.31-hand.y,hand.y));
                highp float d=min(ring,min(needle,length(p)-.069));
                lowp float a=(1.-smoothstep(-aa,aa,d))*qt_Opacity;
                gl_FragColor=vec4(0.,.78,.70,1.)*a;
            }"
    }
    Loader {
        anchors.right:parent.right; anchors.rightMargin:27; anchors.verticalCenter:parent.verticalCenter
        width:30; height:30; opacity:button.checkOpacity*button.inkOpacity
        active:button.connecting
        sourceComponent: ActivitySpinner { ink:Qt.tint("white",Qt.rgba(.10,.10,.10,button.emphasis)) }
    }
    SymbolIcon {
        visible:button.checkOpacity>0 && !button.connecting; opacity:button.checkOpacity*button.inkOpacity
        anchors.right:parent.right; anchors.rightMargin:26; anchors.verticalCenter:parent.verticalCenter
        width:32; height:32
        symbol:button.checkLevel>0 ? "checkmark.circle.fill" : "circle"
        mode:"mono"
        ink:Qt.tint("white",Qt.rgba(.10,.10,.10,button.emphasis))
    }
    Loader {
        active: button.glyph==='moon'
        x:mark.x; y:mark.y; width:mark.width; height:width
        sourceComponent: Rectangle {
            id: moonBadge
            radius: width/2
            readonly property bool desired: !!button.center && button.center.doNotDisturb
            // Both directions keep the old fill through the thinning and empty frames.
            // Only the new crescent's reveal drives the change of fill.
            readonly property real newMoonEdge: .375
            property real phasePosition: 1
            property real badgeStartPhase: 1
            property real badgeFrom: 0
            property real activeBlend: 0
            property bool ready: false
            function retarget() {
                moonTravel.stop();
                var target=desired ? 0 : 1;
                badgeFrom=activeBlend;
                badgeStartPhase=desired ? Math.min(phasePosition,newMoonEdge) : Math.max(phasePosition,1-newMoonEdge);
                if (!visible || button.center.reveal < .99 || target===phasePosition) {
                    phasePosition=target;
                    activeBlend=1-target;
                    return;
                }
                moonTravel.to=target;
                moonTravel.duration=Math.max(1,Math.round(980*Math.abs(target-phasePosition)));
                moonTravel.start();
            }
            Component.onCompleted: { ready=true; retarget(); }
            onDesiredChanged: if (ready) retarget()
            onPhasePositionChanged: {
                var target=desired ? 0 : 1;
                var span=target-badgeStartPhase;
                var p=span ? (phasePosition-badgeStartPhase)/span : 1;
                activeBlend=badgeFrom+(1-target-badgeFrom)*Motion.at(Motion.moonBadge,p);
            }
            NumberAnimation { id: moonTravel; target: moonBadge; property: "phasePosition" }
            color:Qt.rgba(.82,.82,.83,(1-activeBlend)*(.26+.74*button.emphasis))
            CenterSurface {
                anchors.fill:parent; center:button.center; motion:button.motion+button.scale
                visible:moonBadge.visible && opacity>0; opacity:moonBadge.activeBlend*(1-button.emphasis); focusAmount:1
                rimVisibility: 0
            }
            Image { id:moonMask; visible:false; source:'../../assets/ui/control-center/moon-phase.png'; smooth:true }
            ShaderEffect {
                anchors.centerIn:parent; width:parent.width*.66; height:width
                property variant source:moonMask
                // Use the clean, dark-on-gray native silhouette for both halves, including purple ink.
                property real framePosition:21*Math.max(0,1-Math.min(moonBadge.phasePosition,1-moonBadge.phasePosition)/moonBadge.newMoonEdge)
                property color ink:Qt.tint(Qt.rgba(1-button.emphasis,1-button.emphasis,1-button.emphasis,1),
                                            Qt.rgba(.345,.337,.839,moonBadge.phasePosition<.5 ? 1 : 0))
                fragmentShader:"varying highp vec2 qt_TexCoord0; uniform sampler2D source; uniform lowp vec4 ink;
                    uniform highp float framePosition; uniform lowp float qt_Opacity;
                    highp float coverage(highp float frame){
                        highp vec2 cell=vec2(mod(frame,6.0),floor(frame/6.0));
                        return texture2D(source,(cell*32.0+1.5+28.0*qt_TexCoord0)/vec2(192.0,128.0)).r;
                    }
                    void main(){
                        highp float f=floor(framePosition);
                        gl_FragColor=ink*mix(coverage(f),coverage(min(f+1.0,21.0)),fract(framePosition))*qt_Opacity;
                    }"
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent; enabled: button.interactive
        hoverEnabled: button.center.pointerEnabled
        onPositionChanged: if (containsMouse) button.pointed()
        onPressed: button.pointed()
        onClicked: { button.pointed(); button.activated(); }
    }
}
