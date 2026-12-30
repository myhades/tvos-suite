import QtQuick 2.9
import "../profiles"
import "../audio"
import "../camera"
import "../design/materials/GlassLighting.js" as Lighting
import "../design/materials/MaterialStyles.js" as Styles
import QtQuick.Window 2.3
import "../ui"
import "CenterMotion.js" as Motion

Item {
    id: center
    // Qt 5 applies the window DPR to layer.textureSize. Account here for the
    // launcher viewport scale and keep text masks stable while focus moves.
    readonly property real viewportScale: Window.window && width && height
        ? Math.min(Window.window.width/width, Window.window.height/height) : 1
    function layerSize(w,h,oversample) {
        var scale = Math.max(1, viewportScale * oversample);
        return Qt.size(Math.max(1, Math.ceil(w*scale)), Math.max(1, Math.ceil(h*scale)));
    }

    property Item scene
    property Item controlsPanel: null
    property bool sampledBackground: false
    property Item cameraFeed
    property Item cameraHost
    readonly property var cameraDevices: cameraHost ? cameraHost.viewerCameras : []
    function gridFeed(index) { return cameraHost ? cameraHost.cameraFeedAt(index) : null; }
    property Item cameraBackground
    readonly property bool gridActive: cameraView.gridBackdrop > 0 || cameraView.layout === "grid"
    property double snapshotTime: 0
    property bool hasHomeCamera: true
    property bool showHomeTab: true
    property string cameraSymbol
    property bool canPinCamera: false
    property int pinCorner: 0
    property var cameraAccessories: []
    readonly property string cameraRoom: cameraHost && cameraHost.companionCamera ? cameraHost.companionCamera.room || "" : ""
    signal accessoryRequested(string id)
    property int cameraChoices: 0
    property int cameraIndex: 0
    property var companionScenes: null
    property var runScene
    SceneFeedback { id: sceneFeedback; active: center.opened && center.page==="home" }
    readonly property alias sceneActions: sceneFeedback
    signal cameraStep(int direction)
    readonly property int sceneCount: companionScenes === null ? 3 : companionScenes.length
    readonly property int homeItemCount: sceneCount + (hasHomeCamera ? 1 : 0)
    readonly property int sceneStart: hasHomeCamera ? 1 : 0
    property bool enteredHome: false
    // Keep an audio list for this presentation only. Visits to other tabs
    // should not pay for speaker controls unless the user pauses on Audio.
    property bool audioPrepared: false
    readonly property string focusedControl: opened && page==='controls' && controls[row] ? controls[row].icon : ''
    readonly property bool preparingAudio: focusedControl==='audio'
    Timer {
        interval: 80
        running: center.preparingAudio && !center.audioPrepared
        onTriggered: center.audioPrepared=true
    }
    readonly property bool cameraInUse: hasHomeCamera && blocking && enteredHome
    onHomeItemCountChanged: if (page === "home") row = Math.min(row, homeItemCount - 1)
    property string cameraName
    signal cameraOpened()
    property url cameraImage
    signal pinRequested(var still)
    readonly property bool cameraExpanded: cameraView.expanded
    readonly property bool cameraFullScreen: cameraView.layout==="full"
    readonly property int sceneTop: hasHomeCamera ? 309 : 0
    function closeCamera() { cameraView.close(); }
    property var device
    property var media: ({})
    readonly property bool hasMediaTime: !!media && media.duration>0 && media.position>=0
    readonly property int mediaPanelHeight: hasMediaTime ? 292 : 248
    readonly property bool canToggleMedia: !!(media && media.canToggle)
    onCanToggleMediaChanged: if (!canToggleMedia && page==='media' && row>0) row=0
    signal mediaToggleRequested()
    signal mediaAppRequested(string id)
    property string endTimeText
    signal powerRequested()
    signal destinationRequested(string destination)
    function outputGlyph(route) {
        return route ? device.outputGlyph(route.id) : 'audio';
    }
    function durationLabel(minutes) {
        if (minutes===120) return Ui.text('2 Hours');
        if (minutes===60) return Ui.text('1 Hour');
        return Ui.text('%1 Minutes',minutes);
    }
    property bool doNotDisturb: false
    signal quietRequested()
    property string clockText
    property var profiles: []
    property int activeProfile:0
    signal profileChosen(int index)
    property string initial
    property rect avatarOrigin: Qt.rect(0,0,0,0)
    readonly property bool usesStatusAvatar: blocking && avatarOrigin.width > 0
    property bool pointerEnabled: true
    property bool opened: false
    readonly property bool blocking: opened || cover > 0 || reveal > 0
    readonly property alias backdrop: background
    property string page: 'controls'
    property int tab: 1
    property int row: -1
    property int direction: 1
    property int focusContext: 0
    property bool confirmHeld: false
    readonly property var timerChoices: device.durations
    property real departureScale: 1.05
    readonly property real morphSourceScale: detailEntering ? departureScale : 1.05
    property string lastCountdown: ''
    property string lastEndTime: ''
    property real lastFraction: 1
    function cancelTimer() {
        lastCountdown=device.deadline ? device.timerText : Ui.text('Timer Active');
        lastEndTime=endTimeText;
        lastFraction=device.deadline ? device.seconds/(device.minutes*60) : 1;
        device.setTimer(0);
    }
    Connections {
        target:center.device
        onMinutesChanged: Qt.callLater(function(){
            if (center.opened && center.page==='countdown' && !center.morphing && !center.device.minutes) center.leaveDetail();
        })
    }
    readonly property var tabs: (media && media.active ? ['media'] : []).concat(
        showHomeTab ? ['home','controls','profile'] : ['controls','profile'])
    onTabsChanged: {
        if ((page==='media' || page==='home') && tabs.indexOf(page)<0) {
            if (page==='home' && cameraView) cameraView.close();
            page='controls'; row=-1;
        }
        tab=Math.max(0,tabs.indexOf(tabs.indexOf(page)>=0 ? page : 'controls'));
    }
    readonly property var controls: [
        {icon:'power', title:'Power Off', x:0,y:0,w:208,h:208,kind:'power'},
        {icon:'ethernet', title:'Ethernet', x:224,y:0,w:208,h:96},
        {icon:'moon', title:'Do Not Disturb', x:224,y:112,w:208,h:96},
        {icon:'audio', title:'Audio', x:0,y:224,w:208,h:96},
        {icon:'timer', title:'Sleep Timer', x:224,y:224,w:208,h:96},
        {icon:'game', x:0,y:336,w:96,h:96}, {icon:'accessibility', x:112,y:336,w:96,h:96},
        {icon:'restrictions', x:224,y:336,w:96,h:96}, {icon:'search', x:336,y:336,w:96,h:96}
    ]
    // Up, down, left and right neighbours. -1 returns to the tab strip.
    readonly property var neighbours: [
        [-1,3,0,1],[-1,2,0,1],[1,4,0,2],[0,5,3,4],[2,7,3,4],
        [3,5,5,6],[3,6,5,7],[4,7,6,8],[4,8,7,8]
    ]
    property real cover: 0
    property real reveal: 0
    onOpenedChanged: {
        if (!opened) { confirmHeld=false; speakerFocus.focused=false; }
        exposure.begin();
    }
    onPageChanged: {
        confirmHeld=false;
        if (page==="audio") { audioTarget=0; audioPrepared=true; }
        if (opened && page==="home") enteredHome=true;
    }
    onRowChanged: { confirmHeld=false; followAudio(); }
    onCameraExpandedChanged: confirmHeld=false
    Timer {
        id: exposure
        property double started: 0
        property real oldCover: 0
        property real oldReveal: 0
        property bool presented: false
        property double lastFrame: 0
        property real shownMs: 0
        interval: 8; repeat: true
        function begin() {
            stop();
            oldCover=center.cover; oldReveal=center.reveal;
            started=Date.now(); shownMs=0; lastFrame=0;
            presented=center.opened && center.sampledBackground && !!center.Window.window;
            if (presented) center.Window.window.update();
            else restart();
        }
        function advance(elapsed) {
            var target=center.opened ? 1 : 0;
            center.cover=oldCover+(target-oldCover)*Motion.at(target ? Motion.shadeIn : Motion.shadeOut,elapsed);
            center.reveal=oldReveal+(target-oldReveal)*Motion.at(target ? Motion.grow : Motion.shrink,elapsed);
            if (center.cover===target && center.reveal===target) {
                presented=false;
                stop();
            }
        }
        function frame() {
            if (!presented) return;
            var now=Date.now();
            // Cold shader setup can occupy several refreshes. Count at most
            // two 60 Hz intervals per presented frame to keep the entrance visible.
            shownMs+=lastFrame ? Math.max(1,Math.min(33,now-lastFrame)) : 16;
            lastFrame=now;
            advance(shownMs);
            if (presented) center.Window.window.update();
        }
        onTriggered: advance(Math.max(0,Date.now()-started))
    }
    Connections {
        target: exposure.presented ? center.Window.window : null
        onFrameSwapped: exposure.frame()
    }
    Connections {
        target: center.Window.window
        onActiveChanged: if (target && !target.active) center.confirmHeld=false
    }
    property real detailElapsed: 0
    readonly property bool detailEntering: flight.entering
    property real detailFraction: 0
    SpeakerFocus {
        id: speakerFocus
        device: center.device
        route: center.page==='audio' && center.device.centerRoutes[center.row] ? center.device.centerRoutes[center.row].id : ""
        onFocusedChanged: center.confirmHeld=false
    }
    readonly property alias audioSlider: speakerFocus
    function stepAudio(key) {
        if (speakerFocus.consume(key)) return;
        var up=key===Qt.Key_Up;
        if (!up && key!==Qt.Key_Down) return;
        if (!up && row>=audioCount-1) return;
        row+=up ? -1 : 1;
        speakerFocus.enter(up);
    }
    readonly property int audioCount: device.centerRoutes.length
    readonly property int speakerStart: device.localRoutes.length
    readonly property int audioHeader: device.speakers.length ? 76 : 0
    readonly property int audioViewport: 1080 - stage.y - 48
    readonly property var audioLayout: {
        var offsets=[], y=0;
        for (var i=0; i<audioCount; ++i) {
            if (i===speakerStart) y+=audioHeader;
            offsets.push(y);
            y+=106+(device.showSlider(device.centerRoutes[i].id) ? 66 : 0);
        }
        offsets.push(y);
        return offsets;
    }
    readonly property int audioHeight: Math.max(96,Math.min(1080-stage.y,audioLayout[audioCount]-10))
    property real audioTarget: 0
    property real audioScroll: audioTarget
    Behavior on audioScroll {
        enabled: center.page==='audio' && center.opened && !center.morphing
        NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
    }
    function followAudio() {
        if (page!=='audio') return;
        if (row>=audioCount) row=Math.max(0,audioCount-1);
        if (row<=0 || !audioCount) { audioTarget=0; return; }
        var top=audioLayout[row];
        var bottom=top+96+(device.showSlider(device.centerRoutes[row].id) ? 66 : 0);
        var limit=Math.max(0,audioLayout[audioCount]-10-audioViewport);
        // Keep a row of travel in reserve for key repeats. At either end
        // the list stops and the focus continues to the first or last item.
        var margin=106;
        audioTarget=Math.max(0,Math.min(limit,top-margin,Math.max(audioTarget,bottom+margin-audioViewport)));
    }
    onAudioLayoutChanged: followAudio()
    onAudioCountChanged: if (page==='audio' && row>=audioCount) row=Math.max(0,audioCount-1)
    property int detailRow: 0
    property bool restrictionsEnabled: false
    readonly property int shortcutCount: page==="accessibility" ? Accessibility.shortcuts.length : 0
    signal accessibilityToggle(string key)
    // Expose the actual focused delegate, including its dynamic value and bounds.
    function hoverItem() {
        if (cameraExpanded || morphing) return null;
        if (row<0) return tabIcons.itemAt(tab);
        if (page==="countdown") return countdown.button;
        if (detailCard.visible) return detailCard.buttonAt(row);
        for (var i=0; i<pages.count; ++i) {
            var panel=pages.itemAt(i);
            if (panel && panel.current) return panel.buttonAt(row);
        }
        return null;
    }
    property int detailSource: -1
    property string detailName: ''
    readonly property bool morphing: flight.running
    readonly property bool restoringSourceShadow: !flight.entering && (flight.running || returnShadowDelay.running) &&
                                                   page==='controls' && row===detailSource
    Timer { id: returnShadowDelay; interval: 65 }
    Timer {
        id: flight
        interval:8; repeat:true
        property bool entering
        property double started:0
        function begin(forward) {
            entering=forward;
            if (Accessibility.reduced) {
                center.detailFraction = forward ? 1 : 0;
                center.direction = 0;
                detailFade.restart();
                return;
            }
            center.detailElapsed=0; center.detailFraction=forward ? 0 : 1; started=Date.now(); restart();
        }
        onTriggered: {
            var elapsed=Math.max(0,Date.now()-started);
            center.detailElapsed=elapsed;
            var reference=entering ? Motion.infoTravel : Motion.infoReturn;
            var duration=reference[reference.length-1][0];
            var p;
            if (center.detailName==='timer' || center.detailName==='audio') {
                duration=entering ? Motion.listTravel.duration : Motion.listReturn.duration;
                p=Motion.listProgress(entering,elapsed);
            } else if (center.detailName==='countdown') {
                var curve=entering ? Motion.detailTravel : Motion.detailReturn;
                p=Motion.at(curve,elapsed*curve[curve.length-1][0]/duration);
            } else p=Motion.at(reference,elapsed);
            center.detailFraction=entering ? p : 1-p;
            if (elapsed>=duration) {
                if (!entering) returnShadowDelay.restart();
                stop();
            }
        }
    }
    readonly property real panelAlpha: priming ? 1 :
        cameraView.panelVisibility*Math.max(0,Math.min(1,(reveal-0.16)/0.67))
    readonly property real homeStageScale: 440/432
    property bool priming: false
    // Let Qt create the nested text and symbol layers for the tiny offscreen
    // warmup. A hidden ancestor otherwise suppresses the layers entirely.
    visible: blocking || priming
    enabled: blocking
    function resetNavigation() {
        enteredHome=false;
        audioPrepared=false;
        direction=0; flight.stop(); returnShadowDelay.stop();
        detailFraction=0; detailElapsed=0; detailName=''; detailSource=-1;
        tab=tabs.indexOf('controls'); row=-1; page='controls'; audioTarget=0;
    }
    function releaseSession() {
        if (blocking) return;
        resetNavigation();
        for (var i=0; i<pages.count; ++i) {
            var panel=pages.itemAt(i);
            if (panel) panel.settle();
        }
        cameraView.resetSession();
    }
    function open() {
        if (opened) return;
        resetNavigation();
        opened=true;
    }
    function dismiss() { cameraView.close(); opened=false; }
    function chooseTab(index) {
        if (!opened || morphing || cameraExpanded || index < 0 || index >= tabs.length) return;

        direction=index === tab ? 0 : index>tab ? 1 : -1;
        row=-1; tab=index; page=tabs[index];
    }
    function openCamera(origin) {
        if (!hasHomeCamera) return;
        if (origin && origin.width > 0) {
            tab=tabs.indexOf("home"); page="home"; row=0;
            cameraView.openFromPin(origin);
        } else {
            chooseTab(tabs.indexOf("home")); row=0;
            cameraView.open();
        }
    }
    function timerSaved(duration) {
        if (page!=='timer' && page!=='countdown') return;
        leaveDetail();
    }
    function leaveDetail() {
        focusContext++;
        direction=-1; detailRow=Math.max(0,row);
        flight.begin(false);
        page=tabs[tab]; row=detailSource;
    }
    function enterPage(name) {
        var grid=pages.itemAt(0), source=grid && grid.buttonAt(row);
        departureScale=source ? source.scale : 1.05;
        direction=1; detailRow=0; detailSource=row; detailName=name;
        flight.begin(true);
        page=name; row=0;
    }
    function activate() {
        focusContext++;
        if (!opened || morphing || device.saving) return;
        if (row < 0) { row=0; return; }
        if (page==='profile') { profileChosen(row); return; }
        if (page === 'controls') {
            var name=controls[row].icon;
            if (name==='power') { powerRequested(); return; }
            if (name==='moon') { quietRequested(); return; }
            if (name==='ethernet' || name==='search') { destinationRequested(name); return; }
            if (name==='timer') {
                if (device.minutes) enterPage('countdown');
                else if (timerChoices.length) enterPage('timer');
                else device.failed({errorText:'service unavailable'});
                return;
            }
            if (['audio','accessibility','game','restrictions'].indexOf(name)>=0) enterPage(name);
        } else if (page==='home') {
            if (hasHomeCamera && row===0) cameraView.open();
            else if (homePageItem) homePageItem.selectScene(row-sceneStart);
        } else if (page==='media') {
            if (row===0 && media.app) mediaAppRequested(media.app);
            else if (canToggleMedia) mediaToggleRequested();
        }
        else if (page==='audio' && !speakerFocus.focused) device.chooseOutput(row);
        else if (page==='timer' && timerChoices[row]) device.setTimer(timerChoices[row]);
        else if (page==='countdown') cancelTimer();
        else if (page==='accessibility' && row<shortcutCount) accessibilityToggle(Accessibility.shortcuts[row]);
        else if (detailCard.visible) destinationRequested(page==="restrictions" && restrictionsEnabled && row===0 ? "restrictionsOff" : page);
    }
    function navigate(key, back, okay, repeat, released) {
        if (released) {
            if (!okay || repeat || !confirmHeld) return;
            if (opened && !morphing && !device.saving) {
                if (cameraExpanded) cameraView.navigate(key,false,true,false);
                else activate();
            }
            confirmHeld=false;
            return;
        }
        if (!opened || morphing || device.saving) return;
        if (okay) { if (!repeat) confirmHeld=true; return; }
        if (cameraExpanded) { cameraView.navigate(key,back,okay,repeat); return; }
        if (back) {
            if (repeat) return;
            confirmHeld=false;
            if (page !== tabs[tab]) {
                leaveDetail();
            }
            else dismiss();
            return;
        }
        var axis=[Qt.Key_Up,Qt.Key_Down,Qt.Key_Left,Qt.Key_Right].indexOf(key);
        if (axis<0) return;
        if (row<0) {
            if (axis===1 && (page!=="home" || homeItemCount)) row=0;
            else if (axis===2 || axis===3) chooseTab(tab+(axis===2 ? -1 : 1));
        } else if (page==='restrictions' && restrictionsEnabled) {
            if (axis<2) row=axis;
        } else if (page==='accessibility') {
            if (axis===0) row=Math.max(0,row-1);
            if (axis===1) row=Math.min(shortcutCount,row+1);
        } else if (page==='profile') {
            if (axis===0) row=row<2 ? -1 : row-2;
            else if (axis===1 && row+2<=profiles.length) row+=2;
            else if (axis===1 && row%2 && row+1===profiles.length) row++;
            else if (axis===2 && row%2) row--;
            else if (axis===3 && !(row%2) && row<profiles.length) row++;
        } else if (page==='audio') {
            stepAudio(key);
        } else if (page==='controls') row=neighbours[row][axis];
        else if (page==='home') {
            if (hasHomeCamera && row===0) {
                if (axis===0) row=-1;
                else if (axis===1 && sceneCount) row=1;
                else if (axis>=2 && cameraChoices>1) cameraView.step(axis===2 ? -1 : 1);
                return;
            }
            var i = row - sceneStart;
            if (axis===0) row = i<2 ? sceneStart-1 : row-2;
            else if (axis===1 && i+2<sceneCount) row += 2;
            else if (axis===1 && i+1<sceneCount && i%2===0) row++;
            else if (axis===2 && i%2===1) row--;
            else if (axis===3 && i%2===0 && i+1<sceneCount) row++;
        }
        else if (axis===0) row=Math.max(-1,row-1);
        else if (axis===1) row=Math.min(page==='media' && media.app && canToggleMedia ? 1 : page==='timer' ? timerChoices.length-1 : 0,row+1);
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: center.dismiss()
        onWheel: {
            if (center.page==="audio" && !center.morphing && center.audioCount && wheel.angleDelta.y)
                center.stepAudio(wheel.angleDelta.y<0 ? Qt.Key_Down : Qt.Key_Up);
            wheel.accepted=true;
        }
    }
    CenterBackdrop {
        id: background; anchors.fill: parent
        opacity: cameraView.layout==="pip" ? 1-cameraView.travel : 1
        scene: center.scene; reveal: center.cover
        blurProgress: center.reveal
        sampledBackground: center.sampledBackground
        headerRect: Qt.rect(1380+390*(1-center.reveal),40,496-390*(1-center.reveal),80)
        panelRect: Qt.rect(stage.x+stage.width-(stage.width+24)*stage.scale,stage.y,
                           (stage.width+48)*stage.scale,stage.fieldHeight*stage.scale)
        panelCorner: stage.scale * (((detailCard.visible && detailCard.inset>0) || countdown.visible) ? 71*center.detailFraction : 72*stage.profileOpacity)
    }

    // In the recording the header spreads from the avatar end as the tiles grow below it.
    Item {
        id: header
        z: center.audioScroll>0 && center.detailName==="audio" ? 1 : 0
        x: 1420 + 390*(1-center.reveal); y: 50
        width: 432; height: 60; opacity: center.panelAlpha
        CenterText {
            id: headerClock
            anchors.verticalCenter: parent.verticalCenter
            center: header.parent; motion: center.reveal
            text: center.clockText; color: '#d6ffffff'
            font: Style.centerClock
            anchors.verticalCenterOffset: 1
        }
    }
    Repeater {
        id: tabIcons
        model: center.tabs
        delegate: Item {
            id: tabIcon
            Accessible.name: Ui.text(({media:"Now Playing",controls:"Control Center",home:"Home",profile:"Profiles and Accounts"})[role] || "")
            z: header.z
            readonly property string role: modelData
            readonly property bool liveSymbol: role==='home' || role==='media'
            readonly property bool current: center.tab===index
            readonly property bool selected: current && center.row<0
            property real accent: selected ? 1 : 0
            readonly property point sceneCenter: {
                x; y;
                return tabIcon.mapToItem(center,width/2,height/2);
            }
            readonly property bool movingIntoControls: tabIcon.role!=='profile' && current && !selected
            Behavior on accent {
                NumberAnimation {
                    duration: tabIcon.movingIntoControls ? 120 : 155
                    easing.type: tabIcon.movingIntoControls ? Easing.InOutSine : Easing.OutCubic
                }
            }
            property real restingAvatarSize: current ? (selected ? 54 : 50) : 38
            Behavior on restingAvatarSize { NumberAnimation { duration:155; easing.type:Easing.OutCubic } }
            readonly property bool flyingAvatar: role==='profile' && center.usesStatusAvatar
            readonly property real avatarSize: flyingAvatar ? center.avatarOrigin.width +
                (restingAvatarSize-center.avatarOrigin.width)*center.reveal : restingAvatarSize
            property real discSize: selected ? 58 : 50
            Behavior on discSize {
                enabled: tabIcon.role!=='profile' && tabIcon.current && center.reveal>=0.99
                NumberAnimation {
                    duration: tabIcon.movingIntoControls ? 350 : 155
                    easing.type: Easing.Bezier
                    easing.bezierCurve: [0.30,0.0,0.35,0.91,1.0,1.0]
                }
            }
            x: flyingAvatar ? center.avatarOrigin.x + (center.avatarOrigin.width-width)/2 +
                (1793-center.avatarOrigin.x-(center.avatarOrigin.width-width)/2)*center.reveal :
                1793-(center.tabs.length-1-index)*60*center.reveal
            y: flyingAvatar ? center.avatarOrigin.y + (center.avatarOrigin.height-height)/2 +
                (50-center.avatarOrigin.y-(center.avatarOrigin.height-height)/2)*center.reveal : role==='controls' ? 51 : 50
            width: 60; height: 60
            opacity: center.priming ? 1 : role==='profile' ?
                cameraView.panelVisibility*(flyingAvatar ? 1 : Math.min(1,center.reveal*2)) : center.panelAlpha
            // On moving down the white focus disc becomes tinted glass. Only its upper arc catches the light.
            ShaderEffect {
                id: modeDisc
                visible: tabIcon.current
                anchors.centerIn: parent
                width: tabIcon.role==='profile' ? tabIcon.avatarSize : tabIcon.discSize; height: width
                z:tabIcon.role==='profile' ? 1 : 0
                readonly property real reflectionGain: Styles.headerDisc.rimGain
                readonly property real directionPower: Styles.headerDisc.directionPower
                readonly property real falloff: Styles.headerDisc.falloff
                property bool rimOnly: tabIcon.role==='profile'
                property real diameter: width
                property real focusAmount: tabIcon.accent
                property real pixelWidth: 1 / Math.max(0.1,center.viewportScale*Screen.devicePixelRatio)
                property real sampleMix: center.backdrop.sampleMix
                property variant backdrop: center.backdrop.soft
                property point sceneCenter: tabIcon.sceneCenter
                property rect sampleRect: center.backdrop.sampleRect
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform highp float reflectionGain;
                    uniform highp float directionPower;
                    uniform highp float falloff;
                    uniform lowp float qt_Opacity;
                    uniform highp float diameter;
                    uniform bool rimOnly;
                    uniform highp float pixelWidth;
                    uniform lowp float focusAmount;
                    uniform sampler2D backdrop;
                    uniform lowp float sampleMix;
                    uniform highp vec2 sceneCenter;
                    uniform highp vec4 sampleRect;
                    " + Lighting.contour + "
                    void main() {
                        highp vec2 p=(qt_TexCoord0-0.5)*diameter;
                        highp float r=length(p);
                        highp float depth=0.5*diameter-r;
                        lowp float coverage=smoothstep(-0.5*pixelWidth,0.5*pixelWidth,depth);
                        lowp vec3 light=vec3(1.0);
                        lowp vec3 tint=vec3(0.346);
                        if (sampleMix>0.0) {
                            highp vec2 uv=(sceneCenter+p-sampleRect.xy)/sampleRect.zw;
                            lowp vec3 art=texture2D(backdrop,uv).rgb;
                            lowp float luma=dot(art,vec3(0.213,0.715,0.072));
                            light=clamp(vec3(0.755)+0.88*art-0.24*luma,0.0,1.0);
                            tint+=0.075*pow(clamp(2.0*r/diameter,0.0,1.0),6.0)+0.38*art;
                        }
                        lowp float top=clamp(-p.y/max(r,0.001),0.0,1.0);
                        lowp float glint=reflectionGain*pow(top,directionPower)*exp(-falloff*max(depth-0.5,0.0));
                        lowp vec4 glass=vec4(mix(tint,light,glint),1.0);
                        if (rimOnly) {
                            lowp float lip=rimCoverage(depth,1.35);
                            gl_FragColor=vec4(light,1.0)*glint*lip*coverage*qt_Opacity;
                        } else gl_FragColor=mix(glass,vec4(1.0),focusAmount)*coverage*qt_Opacity;
                    }"
            }
            Rectangle {
                anchors.centerIn: parent
                width:tabIcon.avatarSize; height:width; radius:width/2
                visible:tabIcon.role==='profile' && tabIcon.accent>0
                color:'#ececf0'
            }
            Image {
                id: tabSource
                visible: false
                smooth: true; mipmap: true
                source: tabIcon.role==='profile' ? '../../assets/ui/profile-avatar.png' :
                        tabIcon.role==='controls' ? '../../assets/ui/control-center/center-tab.png' : ""
            }
            ShaderEffectSource {
                id: liveMask
                visible:false; hideSource:true
                textureSize:center.layerSize(liveArtwork.width,liveArtwork.height,2)
                sourceItem:tabIcon.liveSymbol ? liveArtwork : null
            }
            Item {
                id:liveArtwork; width:tabIcon.role==='home' ? 35 : 32; height:32
                SymbolIcon {
                    anchors.fill:parent; visible:tabIcon.role==='home'
                    glyph:visible ? 'home-tab' : ''
                }
                PlaybackGlyph {
                    anchors.fill:parent; visible:tabIcon.role==='media'
                    playing:visible && !!center.media.playing && center.opened; ink:'white'
                }
            }
            ShaderEffect {
                anchors.centerIn: parent
                readonly property real glyphScale: tabIcon.discSize/58
                width:tabIcon.liveSymbol ? liveArtwork.width*glyphScale : tabIcon.role==='profile' ? tabIcon.avatarSize : tabSource.implicitWidth*glyphScale/4
                height:tabIcon.liveSymbol ? liveArtwork.height*glyphScale : tabIcon.role==='profile' ? width : tabSource.implicitHeight*glyphScale/4
                visible:tabIcon.role!=='profile' || !center.initial
                property variant source:tabIcon.liveSymbol ? liveMask : tabSource
                property real ink: tabIcon.role==='profile' ? 0 : tabIcon.accent
                property bool circle: tabIcon.role==='profile'
                property real inactiveCenter: tabIcon.role!=='profile' && !tabIcon.current ? 1 : 0
                Behavior on inactiveCenter { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                property real sampleMix: center.backdrop.sampleMix
                property variant backdrop: center.backdrop.soft
                property point backdropUv: Qt.point((tabIcon.sceneCenter.x-center.backdrop.sampleRect.x)/center.backdrop.sampleRect.width,
                                                    (tabIcon.sceneCenter.y-center.backdrop.sampleRect.y)/center.backdrop.sampleRect.height)
                property real pixel: 1/Math.max(1,width*center.viewportScale*Screen.devicePixelRatio)
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform lowp float qt_Opacity;
                    uniform lowp float ink;
                    uniform bool circle;
                    uniform lowp float inactiveCenter;
                    uniform sampler2D backdrop;
                    uniform lowp float sampleMix;
                    uniform highp vec2 backdropUv;
                    uniform highp float pixel;
                    void main() {
                        lowp vec4 c=texture2D(source,qt_TexCoord0);
                        highp float d=distance(qt_TexCoord0,vec2(0.5));
                        lowp float a=circle ? 1.0-smoothstep(0.5-pixel,0.5,d) : 1.0;
                        lowp vec3 tint=vec3(1.0-0.94*ink);
                        if (inactiveCenter>0.0) {
                            lowp vec3 art=texture2D(backdrop,backdropUv).rgb*sampleMix;
                            tint=mix(tint,clamp(0.51+0.62*art,0.0,1.0),inactiveCenter);
                        }
                        gl_FragColor=vec4(c.rgb*tint,c.a)*a*qt_Opacity;
                    }"
            }
            ProfileAvatar {
                visible:tabIcon.role==='profile' && !!center.initial; anchors.centerIn:parent
                width:tabIcon.avatarSize; person:center.profiles[center.activeProfile] || null; caption:false
            }
            MouseArea { anchors.fill: parent; onClicked: if (center.opened) center.chooseTab(index) }
        }
    }
    // A Repeater can already report its full count before its last delegate exists.
    property Item homePageItem: null
    Item {
        id: stage
        readonly property real profileOpacity: pages.count>1 && pages.itemAt(1) ? pages.itemAt(1).opacity : 0
        x: 1414; y: 136; width: 432; height: 650
        transformOrigin: Item.TopRight
        property real detailAlpha: 1
        NumberAnimation {
            id: detailFade
            target: stage; property: "detailAlpha"
            from: .2; to: 1; duration: 155; easing.type: Easing.OutQuad
        }
        scale: Accessibility.reduced ? 1 : 0.32+0.68*center.reveal
        opacity: center.panelAlpha * detailAlpha
        // Use the same transition progress as the visible pages and the expanding card.
        readonly property real fieldHeight: {
            if (center.morphing) {
                var to = center.detailName==='timer' ? center.timerChoices.length*90-10 : center.detailName==='countdown' ? 574 : center.detailName==='audio' ? center.audioHeight : detailCard.finalHeight;
                return 432+(to-432)*center.detailFraction;
            }
            if (countdown.visible) return 574;
            if (detailCard.visible) return detailCard.finalHeight;
            var total=0, heightSum=0;
            for (var i=0;i<pages.count;i++) {
                var pageItem=pages.itemAt(i);
                if (pageItem) { total+=pageItem.opacity; heightSum+=pageItem.opacity*pageItem.contentHeight; }
            }
            return total>0 ? heightSum/total : 432;
        }
        SleepCountdown { id:countdown; center:stage.parent; z:1 }
        CenterButton {
            z:2; visible:center.morphing && center.detailName==='countdown' && opacity>0
            opacity:Math.max(0,1-center.detailFraction*3)
            x:224; y:224; width:208; height:96; fixedFocus:true; scale:center.morphSourceScale
            interactive:false; selected:true; center:stage.parent; glyph:'timer'
            label:center.device.timerText; timerAccent:center.device.minutes ? 1 : 0
        }
        CenterInfo { id:detailCard; z:1; center:stage.parent; name:center.detailName }
        CenterButton {
            z: 1; visible: center.morphing && (center.detailName==='timer' || audio); interactive: false
            center: stage.parent; motion: center.detailFraction+center.reveal
            readonly property real p: center.detailFraction
            readonly property bool audio: center.detailName==='audio'
            readonly property var route: audio ? center.device.centerRoutes[center.detailRow] : null
            x:(audio ? 0 : 224)*(1-p); y:224+((audio ? (center.audioLayout[center.detailRow] || 0)-center.audioScroll : 90*center.detailRow)-224)*p
            width:208+224*p; height:96-(audio ? 0 : 16)*p
            inkExtent:Qt.size(432,audio ? 96 : 80)
            flightShadow: visible ? Motion.at(center.detailEntering ? Motion.listIn : Motion.listOut,center.detailElapsed) : 0
            scale:center.morphSourceScale+(1.025-center.morphSourceScale)*p
            // Only the glass changes width. Switch between the two resting
            // layouts while the ink is invisible, including the route checkmark.
            readonly property bool listLabel: center.detailEntering && p>=Motion.listSwap
            readonly property bool showRoute: listLabel && !!route
            fixedFocus:true; selected:true
            layout:listLabel ? 'list' : 'row'
            layoutWidth:listLabel ? 432 : 208
            glyph:showRoute ? center.outputGlyph(route) : audio ? 'audio' : 'timer'
            connecting:showRoute && center.device.outputPending(route.id)
            checkOpacity:showRoute ? 1 : 0
            checkLevel:showRoute && center.device.outputChecked(route.id) ? 1 : 0
            timerAccent: !listLabel && !audio && center.device.minutes ? 1 : 0
            label: !listLabel ? (audio ? Ui.text('Audio') : center.device.timerText) :
                   audio ? (route ? route.label : Ui.text('Loading…')) : center.durationLabel(center.timerChoices[center.detailRow] || 0)
            inkOpacity: Motion.listInk(p, center.detailEntering)
        }
        Repeater {
            id: pages
            onItemAdded: {
                if (item.pageName==='controls') center.controlsPanel=item;
                if (item.pageName==='home') center.homePageItem=item;
            }
            model: ['controls','profile','timer','audio','media','home']
            delegate: CenterPanel { center: stage.parent; pageName: modelData }
        }
    }
    CameraViewer {
        id: cameraView; anchors.fill: parent; center: parent
        imageSource: (tileOpacity>0 || expanded) ? center.cameraImage : ""
        focusScale: center.row===0 && center.page==="home" ? 1.035 : 1
        Behavior on focusScale { NumberAnimation { duration:150; easing.type:Easing.OutCubic } }
        tileWidth: stage.width*center.homeStageScale*stage.scale*focusScale
        readonly property real restingWidth: stage.width*center.homeStageScale*stage.scale
        tileOrigin: Qt.point(stage.x+stage.width-restingWidth + stage.scale*(center.homePageItem ? center.homePageItem.slide : 0)
                             -(tileWidth-restingWidth)/2, stage.y+12*stage.scale-(tileWidth-restingWidth)*9/32)
        tileOpacity: center.hasHomeCamera ? stage.opacity*(center.homePageItem ? center.homePageItem.opacity : 0) : 0
    }
}
