import QtQuick 2.9
import "../audio"
import "../ui"
import "CenterMotion.js" as Motion

Item {
    id: panel
    property Item center
    property string pageName
    readonly property int contentHeight: pageName==='controls' ? 432 : pageName==='profile' ? 560 :
                                         pageName==='timer' ? center.timerChoices.length*90-10 :
                                         pageName==='home' ? center.sceneTop + Math.ceil(Math.min(6,center.sceneCount)/2)*100 : pageName==='media' ? center.mediaPanelHeight : pageName==='audio' ? center.audioHeight : 80
    readonly property bool current: center.page===pageName
    property real slide: 0
    property bool ready: false
    // The opacity layer must draw back into the same rectangle it captures.
    // Include the profile card, focused scale and drop shadow in those bounds.
    readonly property int sideMargin: 64
    readonly property int topMargin: pageName==="audio" ? 136 : 44
    x: slide-sideMargin; y: -topMargin
    width: 432+2*sideMargin; height: pageName==="audio" ? 1080 : 680
    opacity: 0; visible: opacity>0
    enabled: current && center.opened
    readonly property bool scrollingAudio: pageName==="audio" && center.audioScroll>0
    layer.enabled: scrollingAudio || (opacity>0 && opacity<1)
    layer.mipmap: scrollingAudio
    layer.effect: scrollingAudio ? audioFade : null
    Component {
        id: audioFade
        ShaderEffect {
            property variant source
            fragmentShader: "varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform lowp float qt_Opacity;
                void main() {
                    highp vec2 uv=qt_TexCoord0;
                    highp float y=uv.y*1080.;
                    lowp vec4 pixel=texture2D(source,uv);
                    if (y<136.) {
                        highp float fade=1.-smoothstep(42.,136.,y);
                        // Filter the moving list before decimation. Sample four
                        // overlapping mip footprints instead of repeating glyphs.
                        highp vec2 d=fade*vec2(4./560.,4./1080.);
                        highp vec2 e=vec2(d.x,-d.y);
                        highp float bias=log2(1.+10.*fade);
                        pixel=.25*(texture2D(source,uv+d,bias)+texture2D(source,uv-d,bias)
                                  +texture2D(source,uv+e,bias)+texture2D(source,uv-e,bias));
                        pixel*=smoothstep(18.,136.,y)*smoothstep(30.,130.,y);
                    }
                    gl_FragColor=pixel*qt_Opacity;
                }"
        }
    }
    layer.smooth: true
    layer.textureSize: center.layerSize(width,height,1)
    readonly property real motion: center.reveal + slide
    Component.onCompleted: { ready=true; opacity=current?1:0; }
    onCurrentChanged: {
        if (!ready) return;
        change.stop();
        if (!center.opened || !center.direction) { slide=0; opacity=current?1:0; return; }
        change.begin();
    }
    Timer {
        id: change
        interval: 8; repeat: true
        property double started: 0
        property real fromAlpha: 0
        property real entryOffset: 0
        function begin() {
            fromAlpha=panel.opacity;
            // Reversing a switch keeps the partly visible page where it is.
            var arriving = panel.current && !center.morphing && fromAlpha===0;
            entryOffset=arriving ? center.direction*104 : panel.slide;
            panel.slide=entryOffset; started=Date.now(); restart();
        }
        onTriggered: {
            var elapsed=Math.max(0,Date.now()-started);
            var target=panel.current ? 1 : 0;
            panel.opacity=fromAlpha+(target-fromAlpha)*Motion.at(target ? Motion.tabIn : Motion.tabOut,elapsed);
            if (target) panel.slide=entryOffset*(1-Motion.at(Motion.tabTravel,elapsed));
            if (elapsed>=(target?410:160)) stop();
        }
    }

    function selectScene(index) { if (pageName==='home' && loader.item) loader.item.selectScene(index); }
    function buttonAt(index) { return loader.item && loader.item.buttonAt ? loader.item.buttonAt(index) : null; }
    Loader {
        id: loader
        x: panel.sideMargin; y: panel.topMargin+(pageName==="home" ? 12 : 0); width: 432; height: 600
        scale: pageName==="home" ? panel.center.homeStageScale : 1
        transformOrigin: Item.TopRight
        active: panel.visible || panel.current
        sourceComponent: pageName==='controls' ? controls : pageName==='home' ? homePage : pageName==='profile' ? profile : pageName==='media' ? playing : pageName==='audio' ? audioOutputs : timer
    }

    Component { id:homePage; HomePanel { center:panel.center; motion:panel.motion; current:panel.current } }
    Component { id:playing; PlayingPanel { center:panel.center; motion:panel.motion } }
    Component {
        id: controls
        Item {
            function buttonAt(index) { return tiles.itemAt(index); }
            Repeater {
                id: tiles
                model: center.controls
                delegate: CenterButton {
                    visible: !(center.morphing && center.detailSource===index)
                    x:modelData.x; y:modelData.y; width:modelData.w; height:modelData.h
                    center: panel.center; motion: panel.motion
                    layout: modelData.kind || (modelData.title ? 'row' : 'round')
                    radius: layout==='power' ? 66 : height/2
                    glyph:modelData.icon==='ethernet' && center.device.network.active==='wifi' ? 'wifi' : modelData.icon
                    timerAccent:modelData.icon==='timer' && center.device.minutes ? 1 : 0
                    label:modelData.icon==='timer' ? center.device.timerText : modelData.icon==='ethernet' ?
                              (center.device.network.active==='wifi' ? 'Wi-Fi' :
                               Ui.text(center.device.network.active==='wired' ? 'Ethernet' : 'Network')) :
                              modelData.title ? Ui.text(modelData.title) : ''
                    subtitle: glyph === 'wifi' ? center.device.network.ssid || '' : ''
                    selected: panel.current && center.row===index
                    onPointed: if (panel.current && !center.morphing) center.row=index
                    onActivated: if (panel.current && !center.morphing) center.activate()
                }
            }
        }
    }
    Component {
        id: profile
        Item {
            CenterSurface {
                x:-24; y:0; width:480; height:560; radius:72; continuous:true
                center:panel.center; motion:panel.motion
            }
            Image {
                x:85; y:32; width:262; height:213
                source:'../../assets/ui/control-center/account-art.png'; smooth:true; mipmap:true
            }
            CenterText {
                center: panel.center; motion: panel.motion
                x:25; y:273; width:382; height:84
                text:Ui.language==='en' ? 'Sign in to your\nApple Account' : Ui.text('Sign in to your Apple Account')
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter
                wrapMode:Text.WordWrap
                leftPadding:10; rightPadding:10
                font.pixelSize:32; font.weight:Font.Bold; color:'white'
            }
            CenterText {
                center: panel.center; motion: panel.motion
                x:22; y:352; width:388; height:72
                text:Ui.text('Your account is used for iCloud, App Store, and Game Center.')
                horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter; wrapMode:Text.WordWrap
                font.pixelSize:26; font.weight:Font.Medium; color:'#baffffff'
            }
            CenterButton {
                x:0; y:450; width:432; height:80
                center:panel.center; motion:panel.motion; nested:1; layout:'center'; label:Ui.text('Sign In')
                selected:panel.current && center.row===0; onPointed:center.row=0
            }
        }
    }
    Component {
        id: audioOutputs
        Item {
            id: audioList
            y: -panel.center.audioScroll
            readonly property real scroll: -y
            readonly property int split: panel.center.speakerStart
            CenterText {
                center: panel.center; motion: panel.motion+audioList.scroll
                visible: panel.center.audioHeader>0 && y+height>audioList.scroll-136
                x: 4; y: panel.center.audioLayout[audioList.split]-panel.center.audioHeader+12
                width: 424; height: 46; verticalAlignment: Text.AlignVCenter
                text: Ui.text("Speakers").toUpperCase()
                font.pixelSize: 24; font.weight: Font.DemiBold; opacity: .8
                Behavior on y { SpeakerReflow {} }
            }
            CenterText {
                anchors.centerIn:parent; visible:!center.device.outputs.length
                center:panel.center; text:Ui.text(center.device.readingAudio ? 'Loading…' : 'Unavailable'); font.pixelSize:30
            }
            Repeater {
                model:panel.center.device.centerRoutes
                delegate: Item {
                    width:432; height:96
                    y:panel.center.audioLayout[index]
                    Behavior on y { SpeakerReflow {} }
                    visible: y-audioList.scroll > -340 && y-audioList.scroll < 1010 &&
                             !(panel.center.morphing && panel.center.detailRow===index)
                    SpeakerLevel {
                        x:0; y:parent.height+5; width:parent.width
                        device:panel.center.device; route:modelData.id
                        expanded:device.showSlider(route)
                        highlighted:panel.current && panel.center.row===index && panel.center.audioSlider.focused
                        pointerEnabled:panel.current && panel.center.pointerEnabled && !panel.center.morphing
                        onPointed: { panel.center.row=index; panel.center.audioSlider.enter(true); }
                    }
                    CenterButton {
                        anchors.fill: parent
                        interactive: parent.y-audioList.scroll >= -36
                        connecting: center.device.outputPending(modelData.id)
                        checkOpacity: 1
                        layout:'list'; glyph:center.outputGlyph(modelData); label:modelData.label
                        center:panel.center; motion:panel.motion+audioList.scroll+parent.y; selected:panel.current && center.row===index && !center.audioSlider.focused
                        onPointed:if (panel.current && !center.morphing) {center.row=index;center.audioSlider.focused=false;}
                        onActivated:if (panel.current && !center.morphing) {center.row=index;center.activate()}
                        checkLevel:panel.center.device.outputChecked(modelData.id) ? 1 : 0
                    }
                }
            }
        }
    }
    Component {
        id: timer
        Item {
            Repeater {
                model:center.timerChoices
                delegate:CenterButton {
                    visible: !(center.morphing && center.detailRow===index)
                    x:0; y:index*90; width:432; height:80; layout:'list'
                    center:panel.center; motion:panel.motion; label:center.durationLabel(modelData); glyph:'timer'
                    selected:panel.current && center.row===index; onPointed:if (panel.current && !center.morphing) center.row=index
                    onActivated:if (panel.current && !center.morphing) center.activate()
                }
            }
        }
    }
}
