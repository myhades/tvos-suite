import QtQuick 2.9
import "../audio"
import "../ui"
import "../profiles"
import "CenterMotion.js" as Motion

Item {
    id: panel
    property Item center
    property string pageName
    readonly property int contentHeight: pageName==='controls' ? 432 : pageName==='profile' ? profileHeight :
                                         pageName==='timer' ? center.timerChoices.length*90-10 :
                                         pageName==='home' ? center.sceneTop + Math.ceil(Math.min(6,center.sceneCount)/2)*100 : pageName==='media' ? center.mediaPanelHeight : pageName==='audio' ? center.audioHeight : 80
    readonly property int profileHeight: center.profiles.length ? Math.min(3,Math.ceil((center.profiles.length+1)/2))*228 :
        pageName==="profile" && loader.item ? loader.item.invitationHeight : 482
    readonly property bool current: center.page===pageName
    property real slide: 0
    property bool ready: false
    // The opacity layer must draw back into the same rectangle it captures.
    // Include the profile card, focused scale and drop shadow in those bounds.
    readonly property int sideMargin: 64
    readonly property int topMargin: pageName==="audio" ? 136 : 44
    x: slide-sideMargin; y: -topMargin
    width: 432+2*sideMargin; height: pageName==="audio" ? 1080 : Math.max(680,contentHeight+48)
    // Keep nested ink layers eligible for offscreen rendering during the
    // preload. The panel itself stays fully transparent until its normal fade.
    readonly property bool preparing: pageName==='audio' && opacity===0 && (current || center.preparingAudio && center.audioPrepared)
    // Both layers follow the moving button's clock, not the tab slide timer.
    readonly property var listCurve: {
        if (!center.morphing || (center.detailName!=='timer' && center.detailName!=='audio')) return null;
        if (pageName==='controls') return center.detailEntering ? Motion.gridOut : Motion.gridIn;
        if (pageName===center.detailName) return center.detailEntering ? Motion.listIn : Motion.listOut;
        return null;
    }
    property real tabAlpha: 0
    opacity: listCurve ? Motion.at(listCurve,center.detailElapsed) : tabAlpha
    visible: opacity>0 || preparing
    // The grid contracts around its center. Mirror the timer list's measured
    // pivot for Audio's left-hand button, independent of the number of routes.
    transform: Scale {
        id: groupScale
        origin.x: panel.sideMargin + (panel.pageName==='controls' ? 216 : panel.pageName==='audio' ? 48 : 384)
        origin.y: panel.topMargin + (panel.pageName==='controls' ? 216 : 340)
        xScale: panel.listCurve ? Motion.at(panel.listCurve,panel.center.detailElapsed,2) : 1
        yScale: xScale
    }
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
    readonly property real motion: center.reveal + slide + groupScale.xScale
    function settle() {
        change.stop();
        slide=0;
        tabAlpha=current ? 1 : 0;
    }
    Component.onCompleted: { ready=true; settle(); }
    onCurrentChanged: {
        if (!ready) return;
        if (!center.opened || !center.direction || listCurve) { settle(); return; }
        change.begin();
    }
    Timer {
        id: change
        interval: 8; repeat: true
        property double started: 0
        property real fromAlpha: 0
        property real entryOffset: 0
        function begin() {
            fromAlpha=panel.tabAlpha;
            // Reversing a switch keeps the partly visible page where it is.
            var arriving = panel.current && !center.morphing && fromAlpha===0;
            entryOffset=Accessibility.reduced ? 0 : arriving ? center.direction*104 : panel.slide;
            panel.slide=entryOffset; started=Date.now(); restart();
        }
        onTriggered: {
            var elapsed=Math.max(0,Date.now()-started);
            var target=panel.current ? 1 : 0;
            panel.tabAlpha=fromAlpha+(target-fromAlpha)*Motion.at(target ? Motion.tabIn : Motion.tabOut,elapsed);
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
        asynchronous: pageName==='audio'
        active: pageName==='controls' || panel.visible || panel.current ||
                (pageName==='audio' && center.audioPrepared)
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
                    Accessible.name: label ? [label, subtitle].filter(Boolean).join("   ") :
                        Ui.text(({game:"Game Controller",accessibility:"Accessibility",restrictions:"Restrictions",search:"Search"})[glyph] || "")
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
            readonly property int invitationHeight:setupProfile.y+setupProfile.height+8
            function buttonAt(index) { return panel.center.profiles.length ? people.itemAt(index) : setupProfile; }
            Column {
                id:invitation
                visible: !panel.center.profiles.length
                width:432; spacing:12; y:8
                CenterText {
                    center:panel.center; motion:panel.motion
                    anchors.horizontalCenter:parent.horizontalCenter
                    text:"\uDBC0\uDE6D" // SF Pro person.crop.circle
                    font:Style.face(178,Font.Normal)
                }
                CenterText {
                    center:panel.center; motion:panel.motion
                    width:parent.width; horizontalAlignment:Text.AlignHCenter
                    font:Style.face(32,Font.DemiBold)
                    text:Ui.text("Set Up a Profile")
                    wrapMode:Text.WordWrap
                }
                CenterText {
                    center:panel.center; motion:panel.motion
                    x:14; width:404; horizontalAlignment:Text.AlignHCenter
                    font:Style.face(25,Font.Normal); opacity:.82
                    text:Ui.text("Create a profile to personalize your Home Screen. Everyone can have their own layout.")
                    wrapMode:Text.WordWrap
                }
            }
            CenterButton {
                id:setupProfile
                visible:!panel.center.profiles.length
                center:panel.center; motion:panel.motion
                x:10; y:Math.max(398,invitation.y+invitation.height+30); width:412; height:76
                layout:"center"; label:Ui.text("Add Default Profile")
                selected:visible && panel.current && center.row===0
                onActivated:center.activate()
            }
            readonly property int scrollRow:Math.max(0,Math.floor(center.row/2)-2)
            Item {
                y:12-228*parent.scrollRow
                Behavior on y { enabled:!Accessibility.reduced; NumberAnimation { duration:250; easing.type:Easing.OutCubic } }
                Repeater {
                    id: people
                    model:center.profiles.length ? center.profiles.length+1 : 0
                    CenterFocus {
                        id: tile
                        Accessible.name: profile ? profile.name : Ui.text("Add Profile")
                        center: panel.center
                        x:28+202*(index%2); y:228*Math.floor(index/2)
                        width:172; height:width; radius:width/2
                        readonly property var profile: center.profiles[index] || null
                        opacity:Math.floor(index/2)>=parent.parent.scrollRow && Math.floor(index/2)<parent.parent.scrollRow+3 ? 1 : 0
                        visible:opacity>0
                        selected:panel.current && center.row===index
                        pressed:selected && center.confirmHeld
                        CenterSurface {
                            visible:!tile.profile
                            anchors.fill:parent; center:tile.center
                            motion:panel.motion+tile.scale+tile.parent.y
                            focusAmount:tile.emphasis
                        }
                        ProfileAvatar {
                            width:parent.width
                            person:tile.profile
                            externalFocus:true
                            plusFocus:tile.emphasis
                            checked:index===tile.center.activeProfile && !!person
                            selected:tile.selected
                        }
                        MouseArea {
                            anchors.fill:parent; hoverEnabled:center.pointerEnabled
                            onEntered:if (center.pointerEnabled) center.row=index
                            onClicked:{center.row=index;center.activate();}
                        }
                    }
                }
            }
        }
    }
    Component {
        id: audioOutputs
        Item {
            id: audioList
            function buttonAt(index) {
                var loader=outputs.itemAt(index);
                return loader && loader.item ? loader.item.focusTarget : null;
            }
            y: -panel.center.audioScroll
            readonly property real scroll: -y
            readonly property int split: panel.center.speakerStart
            // Reconcile by ID. A discovery refresh must not replace the other
            // buttons, restart their animations or change the focused speaker.
            ListModel { id: routes }
            function syncRoutes() {
                var next=panel.center.device.centerRoutes;
                var focused=panel.current ? panel.center.row : -1;
                var keep=focused>=0 && focused<routes.count ? routes.get(focused).routeId : "";
                for (var i=0; i<next.length; ++i) {
                    var route=next[i], j=i;
                    while (j<routes.count && routes.get(j).routeId!==route.id) ++j;
                    if (j===routes.count) routes.insert(i,{routeId:route.id, routeName:route.label});
                    else {
                        if (j!==i) routes.move(j,i,1);
                        if (routes.get(i).routeName!==route.label) routes.setProperty(i,"routeName",route.label);
                    }
                    if (route.id===keep) panel.center.row=i;
                }
                if (routes.count>next.length) routes.remove(next.length,routes.count-next.length);
                readyRows=Math.min(readyRows,routes.count);
            }
            Component.onCompleted: syncRoutes()
            Connections {
                target: panel.center.device
                onCenterRoutesChanged: Qt.callLater(audioList.syncRoutes)
            }
            // Prepare one visible row per animation tick, starting at the top.
            // The expanding Audio button already draws the first route.
            property int readyRows: 0
            // Draw each newly prepared ink layer before the first visible
            // frame. Keep the target outside the list it samples.
            ShaderEffectSource {
                parent: panel.center
                x: -4; y: -4; width: 1; height: 1
                textureSize: Qt.size(8, 16)
                sourceItem: panel.preparing ? audioList : null
            }
            Timer {
                // While hovering, leave frames for the focus animation and
                // the previous row's ink upload. Never throttle a real open.
                interval: panel.current ? 8 : 16; repeat: true
                running: panel.center.opened && (panel.current || panel.preparing) &&
                         audioList.readyRows<routes.count &&
                         panel.center.audioLayout[audioList.readyRows]-audioList.scroll<1010
                onTriggered: ++audioList.readyRows
            }
            CenterText {
                center: panel.center; motion: panel.motion+audioList.scroll
                visible: opacity>0 && y+height>audioList.scroll-136
                x: 4; y: panel.center.audioLayout[audioList.split]-panel.center.audioHeader+12
                width: 424; height: 46; verticalAlignment: Text.AlignVCenter
                text: Ui.text("Speakers").toUpperCase()
                font: Style.face(24, Font.DemiBold)
                opacity: panel.center.audioHeader>0 ? .8 : 0
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on y { SpeakerReflow {} }
            }
            CenterText {
                anchors.centerIn:parent; visible:!center.device.outputs.length && !panel.center.morphing
                center:panel.center; text:Ui.text(center.device.readingAudio ? 'Loading…' : 'Unavailable'); font: Style.face(30, Font.Normal)
            }
            Repeater {
                id: outputs
                model:routes
                delegate: Loader {
                    id: outputRow
                    // Leaving Audio focus must not force an in-flight row
                    // to finish synchronously. Only entering the page can.
                    asynchronous: !panel.current
                    readonly property string route: routeId || ""
                    width:432; height:96
                    y:panel.center.audioLayout[index] || 0
                    Behavior on y { SpeakerReflow {} }
                    active: index>=0 && index<audioList.readyRows && y-audioList.scroll > -340 && y-audioList.scroll < 1010
                    visible: !(panel.center.morphing && panel.center.detailRow===index)
                    onLoaded: if (panel.opacity>0 && y>=audioList.scroll && y-audioList.scroll<944) appear.start()
                    NumberAnimation { id: appear; target: outputRow; property: "opacity"; from: 0; to: 1; duration: 150; easing.type: Easing.OutCubic }
                    sourceComponent: Item {
                        readonly property Item focusTarget: levelControl.highlighted ? levelControl : routeButton
                        SpeakerLevel {
                            id: levelControl
                            Accessible.name: routeButton.label + (level>=0 ? "   "+Math.round(level)+"%" : "")
                            x:0; y:parent.height+5; width:parent.width
                            device:panel.center.device; route:outputRow.route
                            expanded:device.showSlider(route)
                            highlighted:panel.current && panel.center.row===index && panel.center.audioSlider.focused
                            pointerEnabled:panel.current && panel.center.pointerEnabled && !panel.center.morphing
                            onPointed: { panel.center.row=index; panel.center.audioSlider.enter(true); }
                        }
                        CenterButton {
                            id: routeButton
                            anchors.fill: parent
                            interactive: outputRow.y-audioList.scroll >= -36
                            connecting: center.device.outputPending(outputRow.route)
                            checkOpacity: 1
                            layout:'list'; glyph:center.device.outputGlyph(outputRow.route); label:routeName || ""
                            center:panel.center; motion:panel.motion+audioList.scroll+outputRow.y; selected:panel.current && center.row===index && !center.audioSlider.focused
                            onPointed:if (panel.current && !center.morphing) {center.row=index;center.audioSlider.focused=false;}
                            onActivated:if (panel.current && !center.morphing) {center.row=index;center.activate()}
                            checkLevel:panel.center.device.outputChecked(outputRow.route) ? 1 : 0
                        }
                    }
                }
            }
        }
    }
    Component {
        id: timer
        Item {
            function buttonAt(index) { return durations.itemAt(index); }
            Repeater {
                id: durations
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
