import QtQuick 2.9
import QtQuick.Window 2.3
import "../data/Store.js" as Store
import "SetupPages.js" as Pages
import "controls"
import "../settings/LegalText.js" as LegalText
import "greeting"
import "../design/materials"
import "../design/materials/GlassLighting.js" as Lighting
import "../design/motion"
import "../ui"
import "../design/motion/Curves.js" as Curves
import "../data/Messages.js" as Messages
import "../data/Regions.js" as Regions

FocusScope {
    id: win
    property var capabilities: ({})
    property var backend
    property string deviceLanguage
    property string deviceRegion
    property Component moviePlayer
    // webOS uMedia composites video outside Qt. Keep its window out of
    // offscreen passes and use the matching still for glass refraction.
    property bool externalVideo: false
    readonly property bool videoReady: mountain.ready
    readonly property Item glassSource: externalVideo ? mountain.posterItem : mountain
    property int deviceBack: Qt.Key_Back
    signal prepareHome(var choices)
    signal finished()
    property bool started: false
    property int startupChoice: -1
    readonly property alias openingGreeting: openingStamp
    readonly property real whiteOpacity: 1-openingStamp.fade(80,580,openingStamp.intro)
    readonly property bool interactive: started && !moving && whiteOpacity<=0 && canvas.activeFocus
    property bool ending: false
    readonly property bool showingWelcome: currentStep==="done"
    property real farewell: 0
    // Time zero is the first frame of the final panel dismissal.
    readonly property var dismissCurve: Curves.fromPoints([
        [0,0],[33,.1],[67,.2],[100,.3],[133,.49],[167,.75],[200,.9],[233,.987],[267,1]])
    readonly property real dismissed: Curves.progressAt(dismissCurve,farewell/dismissCurve.duration)
    NumberAnimation {
        id: finishReveal
        target: win; property: "farewell"; from: 0; to: duration
    }
    readonly property alias currentStep: flow.step
    readonly property alias cursor: flow.cursor
    readonly property alias lesson: flow.lesson
    readonly property alias checking: restore.checking
    readonly property alias importing: restore.importing
    readonly property var strings: Pages.localized(language, Messages.spaced)
    SetupSharing {
        id:sharing
        backend:win.backend; strings:win.strings
        watchingKey:win.currentStep==="tmdb"
        photoRequested:!!profileEntry.item && profileEntry.item.sheetDialog.active
        onCredentials:dialog.alert(Ui.text("File Sharing"),message)
        onPhotoHint:if (profileEntry.item)
            profileEntry.item.sheetDialog.message=Ui.text("Use File Sharing to add photos to the “profiles” folder.")+"\n\n"+message
    }
    property string previous: ""
    property int direction: 1
    readonly property bool teaching: currentStep==="remote" && lesson>0
    SetupFlow {
        id:flow; capabilities:win.capabilities
        onTransitioning: win.animateTo(destination,backwards)
        onReturnToGreeting: win.open(false)
        onPairingRequested: link.begin()
        onNameRequested: openName.start()
        onRestoreRequested: restore.begin()
        onCancelRequested: win.cancelPairing()
        onFinishRequested: { win.ending=true; showSpinner.start(); }
    }
    SetupPairing {
        id:link; backend:win.backend; pairing:flow.pairing; suspended:dialog.blocking
        onReady: flow.visit("pair")
        onFailed: dialog.alert(win.strings.pairError[0],win.strings.pairError[1])
        onProgress:flow.pairingChangedTo(step)
    }
    NavigationFeedback {
        directory: Qt.resolvedUrl(Accessibility.mono ? "../../assets/sounds/mono" : "../../assets/sounds")
        foreground: !!win.Window.window && win.Window.window.active
        clicksEnabled: Store.get("prefs", {}).navigationClicks !== false
        effectsEnabled: false
        // A new page, dialog or rescan assigns focus without a navigation click.
        route: win.startupChoice >= 0 ? "chooser" : win.currentStep + (dialog.prepared ? "/dialog" : win.teaching ? "/tutorial" :
               win.currentStep === "backup" ? JSON.stringify(restore.backups) : "")
        selection: String(win.startupChoice >= 0 ? win.startupChoice : dialog.prepared ? dialog.choice : win.currentStep==="language" ? win.langIndex :
                          win.currentStep==="region" ? win.regionIndex : win.teaching ? win.lesson : win.cursor)
        focusCue: win.startupChoice >= 0 || (win.started && !win.ending && !win.importing) ? "focus_change_small" : ""
    }
    function cancelPairing() {
        dialog.presentActions(strings.cancel[0],strings.cancel[1],[
            {label:strings.pair[2],role:"destructive",act:function(){
                link.stop();
                // Back from Updates should go to Home Controls, not a stale code.
                flow.visit("updates",false,0,true);
            }}
        ],{dismissLabel:strings.cancel[2],dismissRole:"normal"});
    }
    // Detailed Setup, 5:58.7–5:59.6. Dismiss the whole window and hold on the aerial.
    function crossRegionBoundary() {
        turn.stop();
        intro.stop();
        turnTime=1100;
        departingTime=symbolTime;
        quickStart.start();
    }
    SequentialAnimation {
        id:quickStart
        NumberAnimation { target:win; property:"introTime"; from:250; to:0; duration:250 }
        PauseAnimation { duration:375 }
        ScriptAction { script:{
            win.previous="";
            win.firstReveal=true;
            flow.reset("setup");
            intro.restart();
        } }
    }
    readonly property bool hasDetails: !!Pages.about[currentStep]
    function confirm() {
        if (hasDetails && cursor===-1) { details.active=true; return; }
        if ((currentStep==="tmdb" || currentStep==="backup") && cursor===0) {
            sharing.open();
            return;
        }
        // Keep the outgoing button in place while focus clears. Lists and
        // the tutorial have their own timing, as do actions that show progress.
        if (["setup","home","privacy","analytics","updates","paired","profileCreated","tmdb"].indexOf(currentStep)>=0 ||
                (cursor>0 && (currentStep==="profileName" || currentStep==="family"))) {
            releaseButton.start();
            return;
        }
        acceptChoice();
    }
    Timer { id:releaseButton; interval:185; onTriggered:win.acceptChoice() }
    function acceptChoice() {
        var paired=currentStep==="tmdb" &&
                   flow.supports("companion") && (flow.paired || backend.is_paired());
        if (paired) backend.prepare_receiver();
        flow.confirm(paired);
    }
    property real busyFade:0
    function finishFailed() {
        busyFade=0;
        ending=false;
        dialog.alert(strings.finishError[0],strings.finishError[1]);
    }
    SequentialAnimation {
        id:showSpinner
        NumberAnimation { target:win; property:"busyFade"; to:1; duration:190; easing.type:Easing.InOutSine }
        ScriptAction { script:win.prepareHome(flow.choices(win.language, win.region)) }
    }
    function revealHome() { sharing.close(); leave.start(); }
    SequentialAnimation {
        id:leave
        NumberAnimation { target:finalStamp; property:"opacity"; to:0; duration:290; easing.type:Easing.InOutSine }
        ScriptAction { script:{
            // Keep the chosen language during Home warmup. Its binding takes
            // over synchronously when the parent releases holdArrival.
            setupLocale.when=false;
            win.finished();
        } }
    }
    readonly property string initial: Messages.resolve("auto",deviceLanguage)
    readonly property string country: Regions.code(deviceRegion)
    readonly property var languages: Messages.greetingOrder(initial)
    property string language: initial
    property string region: country
    readonly property var regionList: Regions.setupChoices(country,language)
    readonly property var regions: regionList.entries
    function name(code) {
        if (code==="CN" && language==="zh-Hans") return "中国大陆";
        if (code==="CN" && language==="zh-Hant") return "中國大陸";
        return Regions.name(code,language);
    }
    Binding { id:setupLocale; target: Ui; property: "language"; when:true; value: win.language }
    property real turnTime: 1100
    readonly property real progress: Curves.progressAt(timing,turnTime/timing.duration)
    function pageOffset(destination) {
        if (currentStep==="welcome") return destination===previous ? 0 : 740;
        if (destination===currentStep) return direction*(1-progress)*740;
        if (destination===previous) return -direction*progress*740;
        return 740;
    }
    function animateTo(targetPage,back) {
        turn.stop();
        if (targetPage==="done") {
            // Keep the last page, selection and illustration still as one layer.
            previous=currentStep;
            return;
        }
        if (showingWelcome) {
            finishReveal.stop();
            farewell=0;
            previous="";
            turnTime=1100;
            introTime=0;
            intro.restart();
            return;
        }
        departingTime=symbolTime;
        firstReveal=false;
        previous=currentStep;
        direction=back ? -1 : 1;
        turnTime=0;
        turn.start();
    }
    // Detailed Setup, 5:55.9. The 30 fps file repeats every fifth frame.
    // Fit the six distinct steps at 24 Hz, without baking in those holds.
    property real introTime: 0
    readonly property var glassCurve: Curves.fromPoints([[0,0],[42,.16],[83,.39],[125,.67],[167,.87],[208,.97],[250,1]])
    // The panel already occludes the writing. Only the bottom hint needs
    // the full, independent fade. List opacity is relative to the panel.
    readonly property var greetingCurve: Curves.fromPoints([[0,0],[83,.02],[125,.12],[167,.24],[208,.42],[250,1]])
    readonly property var hintCurve: Curves.fromPoints([[0,0],[42,.17],[83,.49],[125,.76],[167,.97],[208,1]])
    readonly property var listCurve: Curves.fromPoints([[0,0],[42,0],[83,.24],[125,.69],[167,.95],[208,.99],[250,1]])
    readonly property real reveal: Curves.progressAt(glassCurve,introTime/glassCurve.duration)
    readonly property real content: Curves.progressAt(listCurve,introTime/listCurve.duration)
    // Keep an interrupted entrance at its current pose while the old page slides away.
    property bool firstReveal: true
    property real departingTime: 0
    readonly property int firstSymbolDelay: 300
    readonly property int introDuration: firstSymbolDelay+750
    readonly property real symbolTime: firstReveal ? introTime-firstSymbolDelay : turnTime-317
    function iconTime(current) {
        return current && !quickStart.running ? symbolTime : departingTime;
    }
    property int langIndex: 0
    property int regionIndex: 0
    // Discard early presses, including a key held through the first hint.
    // Later language wipes don't lock the remote again.
    readonly property bool canConfirm: dialog.active || (showingWelcome
        ? !finalStamp.item || finalStamp.item.closingHint>=1
        : currentStep!=="welcome" || (openingStamp.hintOpacity>=1))
    readonly property bool moving: releaseButton.running || sharing.busy || profileEntry.busy || link.preparing || ending || quickStart.running || checking || importing || restore.entering ||
        (showingWelcome && farewell<530) || (turn.running && progress<.982) ||
        (intro.running && (currentStep==="welcome" || introTime<350))
    function open(opening) {
        turn.stop();
        intro.stop();
        if (!opening) {
            departingTime=symbolTime;
            introTime=Math.min(350,introTime);
        }
        turnTime=1100;
        previous=opening ? "" : currentStep;
        flow.reset(opening ? "language" : "welcome");
        intro.restart();
    }
    NumberAnimation {
        id:intro
        target:win; property:"introTime"
        to:win.currentStep==="welcome" ? 0 : win.introDuration
        duration:win.currentStep==="welcome" ? 350 : win.introDuration
    }
    // The 60 Hz Chinese recording tracks the list transition from focus loss.
    // Detailed Setup at 6:17 holds a plain button still for another ~5–6 frames.
    readonly property var timing: Curves.fromPoints([
        [0,0],[17,0],[33,.01],[50,.04],[83,.14],[133,.32],[183,.505],
        [217,.595],[250,.678],[283,.747],[317,.802],[350,.845],
        [400,.895],[450,.93],[500,.953],[567,.973],[650,.986],
        [750,.993],[850,.997],[1033,1]])
    NumberAnimation {
        id: turn
        target:win; property:"turnTime"; from:0; to:1100
        duration:1100
    }
    property int heldKey: 0
    property bool released: false
    function cancelPress() {
        minimumPress.stop();
        heldKey=0;
        released=false;
    }
    function commitPress() {
        var k=heldKey;
        cancelPress();
        if (k) key(k);
    }
    onActiveFocusChanged: if (!activeFocus) cancelPress()
    onCurrentStepChanged: cancelPress()
    // Let even a quick tap reach the compressed pose. A hold never advances.
    Timer { id: minimumPress; interval: 85; onTriggered: if (win.released) win.commitPress() }
    function isConfirm(k) {
        return k===Qt.Key_Return || k===Qt.Key_Enter || k===Qt.Key_Select || k===Qt.Key_Space;
    }
    function key(k) {
        if (!started) return;
        if (moving) return;
        var back=k===Qt.Key_Backspace || k===Qt.Key_Escape || k===Qt.Key_Back || k===win.deviceBack;
        var ok=isConfirm(k);
        var step=k===Qt.Key_Up ? -1 : k===Qt.Key_Down ? 1 : 0;
        if (details.item) {
            if (back) details.item.opened=false;
            else if (step) details.item.scroll(step);
            return;
        }
        if (dialog.blocking) {
            if (!dialog.shown) return;
            if (ok || back) dialog.dismiss(ok);
            else dialog.navigate(k);
            return;
        }
        if (dialog.active || (ok && !canConfirm)) return;
        if (currentStep==="welcome") {
            if (ok) { firstReveal=true; open(true); }
            else if (back) Qt.quit();
        } else if (currentStep==="language") {
            if (back) open(false);
            else if (ok) {
                language=languages[langIndex];
                regionIndex=Math.max(0,regions.indexOf(region));
                flow.visit("region");
            } else langIndex=Math.max(0,Math.min(languages.length-1,langIndex+step));
        } else if (currentStep==="region") {
            if (back) { flow.previous(); }
            else if (ok) {
                region=regions[regionIndex];
                crossRegionBoundary();
            } else regionIndex=Math.max(0,Math.min(regions.length-1,regionIndex+step));
        } else if (teaching) {
            if (back || k===Qt.Key_Left) flow.lesson--;
            else if (ok || (k===Qt.Key_Right && lesson<3)) confirm();
        } else if (back) {
            if (currentStep==="code") {
                link.cancelCode();
                flow.visit("pair",true,0,true);
            } else {
                if (flow.pairing) link.stop();
                flow.previous();
            }
        } else if (ok) confirm();
        else if (!showingWelcome) {
            var count=currentStep==="backup" ? 1+restore.backups.length : strings[currentStep].length-2;
            flow.cursor=Math.max(hasDetails ? -1 : 0,Math.min(count-1,cursor+step));
        }
    }
    Item {
        id:canvas
        width:1920; height:1080; anchors.centerIn:parent
        scale:Math.min(win.width/1920,win.height/1080)
        focus:true
        Keys.onPressed: {
            event.accepted=true;
            var k=event.key;
            if (restore.entering || (win.isConfirm(k) && !win.canConfirm)) return;
            var teachingKey=win.teaching && (k===Qt.Key_Left || k===Qt.Key_Right ||
                    k===Qt.Key_Backspace || k===Qt.Key_Escape || k===Qt.Key_Back || k===win.deviceBack);
            if (win.isConfirm(k) || teachingKey) {
                if (!event.isAutoRepeat && win.started && !win.moving && !win.heldKey) {
                    win.heldKey=k;
                    if (win.currentStep!=="welcome") minimumPress.start();
                }
            } else if (!win.heldKey && (!event.isAutoRepeat || k===Qt.Key_Up || k===Qt.Key_Down)) {
                win.key(k);
            }
        }
        Keys.onReleased: {
            event.accepted=true;
            if (!event.isAutoRepeat && win.heldKey===event.key) {
                if (minimumPress.running) win.released=true;
                else win.commitPress();
            }
        }
        Item {
            id:scene
            anchors.fill:parent
            SetupBackground {
                id: mountain
                anchors.fill: parent
                poster: "assets/himalaya.png"
                movie: Qt.resolvedUrl("assets/himalaya.mp4")
                player: win.moviePlayer
            }
            SetupStamp {
                id: openingStamp
                anchors.fill: parent
                started: win.started
                backdrop: win.glassSource
                preferred: win.initial
                writingFade: 1-Curves.progressAt(win.greetingCurve,win.introTime/win.greetingCurve.duration)
                hintFade: 1-Curves.progressAt(win.hintCurve,win.introTime/win.hintCurve.duration)
                visible: (win.currentStep==="welcome" || win.currentStep==="language") && writingFade>0
            }
            Loader {
                id: finalStamp
                anchors.fill: parent
                active: win.showingWelcome
                sourceComponent: SetupStamp {
                    closing: true
                    preferred: win.language
                    backdrop: win.glassSource
                    busyFade: win.busyFade
                    closingTime: win.farewell
                }
                onLoaded: {
                    finishReveal.duration=530+item.introDuration;
                    finishReveal.restart();
                }
            }
            SetupGlass {
                id: panel
                x:590; y:90; width:740; height:900
                backdrop:win.glassSource; opacity:win.reveal*(1-win.dismissed)*(details.item ? 1-details.item.opacity : 1)
                visible:opacity>0 || intro.running
                clip:true
                Item {
                    anchors.fill:parent
                    // Only travelling pages can cross the rim. At rest text renders directly.
                    layer.enabled:win.progress<1
                    layer.smooth:true
                    layer.textureSize:Qt.size(Math.ceil(width*canvas.scale),Math.ceil(height*canvas.scale))
                    layer.effect:ShaderEffect {
                        property variant source
                        property real inset:panel.surface.rimExtent
                        fragmentShader:"
                            varying highp vec2 qt_TexCoord0;
                            uniform sampler2D source;
                            uniform highp float inset;
                            uniform lowp float qt_Opacity;
                            "+Lighting.contour+"
                            void main() {
                                highp vec2 p=(qt_TexCoord0-.5)*vec2(740.,900.);
                                highp float d=continuousContour(abs(p)-vec2(281.,361.),vec2(89.),vec2(3.),sign(p)).z;
                                gl_FragColor=texture2D(source,qt_TexCoord0)*clamp(-d-inset,0.,1.)*qt_Opacity;
                            }"
                    }
                    Repeater {
                        model:Pages.panels
                        Loader {
                            readonly property string panelName:modelData
                            readonly property bool selected: win.showingWelcome || win.currentStep==="welcome" ? win.previous===panelName : win.currentStep===panelName
                            readonly property bool onStage: (selected && win.dismissed<1 && (win.currentStep!=="welcome" || win.reveal>0)) || (win.previous===panelName && win.progress<1)
                            // Incubate only the upcoming illustrated page. Reuse that
                            // instance during the turn and release it on departure.
                            readonly property bool preparing: (panelName==="family" && win.currentStep==="tmdb" && flow.supports("companion") && !flow.paired) ||
                                (panelName==="remote" && win.currentStep==="updates" && flow.useHome && flow.supports("remote") && flow.tutorialAvailable)
                            active: onStage || preparing
                            visible: onStage
                            asynchronous: !onStage
                            x:win.showingWelcome ? 0 : win.pageOffset(panelName)
                            opacity:win.content*(selected ? 1 : Math.min(1,10*(1-win.progress)))
                            sourceComponent:Component {
                                SetupStep {
                                    onTutorialUnavailable: {
                                        flow.tutorialAvailable=false;
                                        if (flow.step==="remote") flow.visit("done", false, 0, true);
                                    }
                                    pageTime:illustrated ? win.turnTime : 0
                                    shareAction:sharing.label
                                    keyAdded:sharing.keyAdded
                                    clearing:current && releaseButton.running
                                    surface:panel.surface
                                    name:panelName; strings:win.strings
                                    current:selected; cursor:win.cursor; turning:win.moving
                                    waiting:panelName==="tmdb" ? sharing.busy : panelName==="profileName" ? profileEntry.busy || (!current && win.direction>0 && !!flow.profileName)
                                        : panelName==="family" && (link.preparing || (!current && win.currentStep==="pair" && win.direction>0))
                                    address:link.deviceAddress
                                    settings:link.settings
                                    code:link.code
                                    lesson:remote ? win.lesson : 0
                                    tutorialDirection:!win.teaching || !win.heldKey ? 0 :
                                        win.isConfirm(win.heldKey) || win.heldKey===Qt.Key_Right ? 1 : -1
                                    suspended:dialog.active || details.active || refocusDetails.running
                                    pressed:win.isConfirm(win.heldKey) && !details.active && !dialog.active && (!win.teaching || win.lesson===3)
                                    iconTime:win.iconTime(current)
                                }
                            }
                        }
                    }
                    Repeater {
                        model:3
                        delegate: Item {
                            id: sheet
                            readonly property bool backup:index===2
                            readonly property bool second:index===1
                            readonly property var entries:backup ? [sharing.label].concat(restore.backups) : second ? win.regions : win.languages
                            readonly property int cursor:backup ? flow.cursor : second ? win.regionIndex : win.langIndex
                            readonly property string sheetName:backup ? "backup" : second ? "region" : "language"
                            readonly property bool current:win.currentStep===sheetName
                            width:740; height:900
                            x:win.pageOffset(sheetName)
                            visible:Math.abs(x)<width
                            opacity:win.content
                            onCursorChanged: if (current) list.position(!win.moving)
                            onCurrentChanged: if (current) list.position(false)
                            // The heading travels with the rows. Retail 27.3.1 keeps
                            // focus between y=305 and 775 on the 1080p canvas.
                            Item {
                                id: list
                                x:sheet.backup ? 44 : 64; width:740-2*x; height:sheet.height
                                clip:true
                                readonly property int divider:sheet.backup ? 1 : sheet.second ? win.regionList.divider : -1
                                readonly property int gap:sheet.backup ? 34 : divider<0 ? 0 : divider===0 ? 95 : 79
                                readonly property int capacity:Math.ceil(height/86)+4
                                readonly property int origin:sheet.backup ? backupHeader.height+60 : 305
                                onOriginChanged:if (sheet.current) Qt.callLater(position,false)
                                readonly property int first:Math.max(0,Math.floor((scroll-origin+43-gap)/86)-1)
                                readonly property int limit:Math.max(0,center(sheet.entries.length-1)-815)
                                property real scroll:0
                                onLimitChanged:if (sheet.backup && sheet.current) Qt.callLater(position,false)
                                function center(i) { return origin+i*86+(i>=divider ? gap : 0); }
                                function position(animate) {
                                    var y=center(sheet.cursor);
                                    var offset=slide.running ? slide.to : scroll;
                                    var target=Math.max(0,Math.min(limit,Math.max(y-685,Math.min(offset,y-215))));
                                    if (sheet.cursor===0 || (sheet.backup && sheet.cursor===1)) target=0;
                                    if (animate && target===offset) return;
                                    slide.stop();
                                    if (!animate || Accessibility.reduced) scroll=target;
                                    else { slide.to=target; slide.start(); }
                                }
                                FocusScroll { id:slide; target:list; property:"scroll" }
                                Loader {
                                    id:backupHeader
                                    active:sheet.backup && sheet.visible
                                    x:-list.x; y:-list.scroll
                                    sourceComponent:SetupStep {
                                        name:"backup"; strings:win.strings; surface:panel.surface
                                        current:sheet.current; iconTime:win.iconTime(current)
                                        height:headerHeight
                                    }
                                }
                                SetupGlobe {
                                    visible:!sheet.backup
                                    width:89; height:89
                                    x:(list.width-width)/2; y:103-height/2-list.scroll
                                    region:sheet.second
                                    elapsed:win.iconTime(sheet.current)
                                    departure:sheet.current ? 1 : Math.max(0,1-Math.abs(sheet.x)/340)
                                }
                                UiText {
                                    visible:!sheet.backup
                                    x:56; y:181-list.scroll; height:54; width:500
                                    verticalAlignment:Text.AlignVCenter
                                    text:Pages.labels(sheet.second ? win.language : win.initial)[sheet.second ? 1 : 0]
                                    color:Style.setupHeading; font:Style.setupTitle
                                }
                                // Draw glyphs directly at the window resolution. Fade only edge rows.
                                // Reuse a bounded number of rows. The group label never receives focus.
                                Repeater {
                                    model:Math.min(list.capacity,sheet.entries.length)
                                    delegate:Item {
                                        id: row
                                        readonly property int slot:index+list.capacity*Math.max(0,Math.ceil((list.first-index)/list.capacity))
                                        readonly property string entry:sheet.entries[slot] || ""
                                        visible:!!entry && y+height>0 && y<list.height
                                        y:list.center(slot)-43-groupHeight-list.scroll
                                        width:list.width; height:86+groupHeight
                                        readonly property int groupHeight:slot===list.divider ? list.gap : 0
                                        readonly property bool hot:(sheet.current || (win.currentStep==="welcome" && !sheet.second && !sheet.backup)) && sheet.cursor===slot
                                        // The shadow falls on the panel, underneath adjacent pills.
                                        z:hot ? -1 : 0
                                        UiText {
                                            visible:!sheet.backup && row.groupHeight>0; x:56; y:row.groupHeight-57; height:38
                                            verticalAlignment:Text.AlignVCenter
                                            font:Style.tvBody; color:"#abffffff"
                                            text:Pages.labels(win.language)[2]
                                        }
                                        SetupButton {
                                            surface:panel.surface
                                            anchors.horizontalCenter:parent.horizontalCenter
                                            y:row.groupHeight
                                            waiting:sheet.backup && sharing.busy
                                            busy:waiting && row.slot===0
                                            suspended:dialog.active
                                            highlighted:row.hot && !waiting; turning:win.moving
                                            pressed:highlighted && win.heldKey!==0
                                            label:!row.entry ? "" : sheet.backup ? row.entry.replace(/\.tvossuite$/i,"") : sheet.second ? win.name(row.entry) : Ui.languageName(row.entry)
                                        }
                                    }
                                }
                            }
                            // Blend the resolved panel back only at the two edges.
                            // No extra capture of the scrolling list or its text.
                            Repeater {
                                model:2
                                ShaderEffect {
                                    width:list.width; height:96; x:list.x
                                    opacity:Math.min(1,Math.max(0,(index===0 ? list.scroll : list.limit-list.scroll)/height))
                                    visible:opacity>0
                                    y:index===0 ? 0 : sheet.height-height
                                    property variant source:panel.surface
                                    property real fadeEnd:index
                                    property rect area:Qt.rect((sheet.x+x)/panel.width,y/panel.height,
                                                               width/panel.width,height/panel.height)
                                    fragmentShader:"
                                        varying highp vec2 qt_TexCoord0;
                                        uniform sampler2D source;
                                        uniform highp vec4 area;
                                        uniform lowp float fadeEnd;
                                        uniform lowp float qt_Opacity;
                                        void main() {
                                            highp vec2 uv=qt_TexCoord0;
                                            lowp float d=mix(uv.y,1.-uv.y,fadeEnd);
                                            gl_FragColor=texture2D(source,area.xy+uv*area.zw)
                                                *((1.-smoothstep(0.,1.,d))*qt_Opacity);
                                        }"
                                }
                            }
                        }
                    }
                }
            }
        }
        Timer {
            id:openName
            interval:470
            onTriggered:profileEntry.setSource("../profiles/ProfileSheet.qml", {
                host:profileEntry, backdrop:scene, defaultProfile:true,
                draftName:flow.profileName, draftImage:flow.profileImage
            })
        }
        Loader {
            id:profileEntry
            anchors.fill:parent
            focus:!!item
            readonly property bool busy:openName.running || !!item || profileSaved.running
            readonly property var backKeys:[win.deviceBack]
            readonly property var profiles:[]
            property bool submitted:false
            function isOk(key) { return win.isConfirm(key); }
            function isBack(key) {
                return key===Qt.Key_Escape || key===Qt.Key_Back || key===Qt.Key_Backspace || key===win.deviceBack;
            }
            // Keep the draft in the assistant until the final setup transaction.
            function saveProfile(index,name,image) {
                flow.profileName=name;
                flow.profileImage=image;
                submitted=true;
            }
            function closeProfile() {
                if (submitted) profileSaved.start();
                source="";
                canvas.forceActiveFocus();
            }
            onLoaded:{
                submitted=false;
                item.finished.connect(closeProfile);
                item.show("name",0);
            }
        }
        Timer {
            id:profileSaved
            interval:550
            onTriggered:flow.visit("profileCreated",false,0,true)
        }
        SetupRestore {
            id:restore; anchors.fill:parent
            backdrop:scene; backend:win.backend; strings:win.strings
            scanning:win.currentStep==="backup"; cursor:flow.cursor
            paused:!!win.heldKey || dialog.blocking
            onSelected:flow.cursor=index
            onRefocus:canvas.forceActiveFocus()
            onFailed:dialog.alert(win.strings.failed,win.strings.retry)
        }
        Timer { id:refocusDetails; interval:150 }
        Loader {
            id:details
            anchors.fill:parent
            active:false
            sourceComponent:SetupDetails {
                backdrop:win.glassSource
                title:Pages.aboutTitle(win.currentStep,win.strings,Ui.text("About Analytics & Privacy"))
                body:(win.currentStep==="analytics" ? Ui.spaced(LegalText.analytics(win.language)) : win.strings[win.currentStep+"Instructions"]) +
                     "\n\n"+win.strings.moreInfo.replace("%1","github.com/myhades/tvos-suite")
                onClosed:{ refocusDetails.restart(); details.active=false; }
            }
        }
        ConfirmDialog {
            id:dialog; anchors.fill:parent; sceneSource:scene
        }
    }
}
