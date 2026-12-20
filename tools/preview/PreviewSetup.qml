import QtQuick 2.9
import "SetupPages.js" as Pages
import TvosSuite.Preview 1.0
import "../../app/setup"
import "../../app/design/materials"
import "../../app/ui"
import "../../app/design/motion/Curves.js" as Curves
import "../../app/data/Messages.js" as Messages
import "../../app/data/Regions.js" as Regions

FocusScope {
    id: win
    signal finished(var choices)
    property bool sampleBackup: Qt.application.arguments.indexOf("--sample-backup")>=0
    property bool restored: false
    property bool useHome: false
    property bool overrideHome: false
    property bool privacy: false
    property bool paired: false
    property bool automatic: false
    property bool ending: false
    readonly property var steps: ["welcome","language","region","setup","backup","home","remote","privacy","family","pair","code","paired","updates","done"]
    readonly property string currentStep: steps[page]
    property var history: []
    property int cursor: 0
    property int previous: -1
    property int direction: 1
    property bool onTv:false
    property bool previewReturn:true
    readonly property bool privacyEnabled:privacy
    SetupController { id: controller; host:win; Component.onCompleted:load() }
    Timer { id: simulatePair; interval:2700; onTriggered: if (win.currentStep==="code") {win.paired=true; win.switchTo(11);} }
    function previousPage() {
        if (!history.length) return;
        var last=history[history.length-1];
        history=history.slice(0,-1);
        switchTo(last.page,true,last.cursor);
    }
    function confirm() {
        var yes=cursor===0;
        switch (currentStep) {
        case "setup":
            restored=false;
            switchTo(yes ? 4 : 5); break;
        case "backup":
            if (!yes) { previousPage(); break; }
            restored=true; paired=true; automatic=true; privacy=true;
            switchTo(5); break;
        case "home":
            useHome=yes;
            if (!yes) overrideHome=false;
            switchTo(yes ? 6 : restored ? 13 : 7); break;
        case "remote":
            overrideHome=yes; switchTo(restored ? 13 : 7); break;
        case "privacy":
            privacy=yes; switchTo(8); break;
        case "family":
            paired=false; switchTo(yes ? 9 : 12); break;
        case "pair":
            paired=false; switchTo(12); break;
        case "code":
            previousPage(); break;
        case "paired":
            switchTo(12); break;
        case "updates":
            automatic=yes; controller.setAutomatic(yes); switchTo(13); break;
        case "done":
            ending=true;
            controller.finish(useHome,function(ok) {
                if (!ok) { ending=false; return; }
                leave.start();
            });
            break;
        }
    }
    SequentialAnimation {
        id: leave
        NumberAnimation { target:panel; property:"opacity"; to:0; duration:290; easing.type:Easing.InOutSine }
        ScriptAction { script:win.finished({language:win.language, region:win.region, useHome:win.useHome,
                    overrideHome:win.overrideHome, privacy:win.privacy, paired:win.paired,
                    automatic:win.automatic, restored:win.restored}) }
    }
    readonly property string initial: Messages.resolve("auto",tvSnapshot.language)
    readonly property string country: Regions.code(tvSnapshot.region) || "US"
    readonly property var labels: ({
        "zh-Hans":["简体中文","语言","国家或地区","更多国家和地区","按下中央按钮继续。"],
        "zh-Hant":["繁體中文","語言","國家或地區","更多國家和地區","按下中央按鈕繼續。"],
        en:["English","Language","Country or Region","More Countries and Regions","Press the center button to continue."],
        de:["Deutsch","Sprache","Land oder Region","Weitere Länder und Regionen","Drücke zum Fortfahren die mittlere Taste."]
    })
    readonly property var languages: {
        var supported=Messages.languageChoices(initial);
        return [initial].concat(["en","zh-Hans","zh-Hant","de"].filter(function(tag){
            return tag!==initial && supported.indexOf(tag)>=0;
        }));
    }
    property string language: initial
    property string region: country
    readonly property var regions: Regions.choices(country,language).slice(1)
    function name(code) {
        if (code==="CN" && language==="zh-Hans") return "中国大陆";
        if (code==="CN" && language==="zh-Hant") return "中國大陸";
        return Regions.name(code,language);
    }
    Binding { target: Ui; property: "language"; value: win.language }
    property int page: 0
    property real turnTime: 1
    readonly property real progress: Curves.progressAt(timing,turnTime)
    function pageOffset(number) {
        if (!page && number===1) return 0;
        if (number===page) return direction*(1-progress)*740;
        if (number===previous) return -direction*progress*740;
        return 740;
    }
    function switchTo(targetPage,back,oldCursor) {
        simulatePair.stop();
        turn.stop();
        if (!back) history=history.concat([{page:page,cursor:cursor}]);
        previous=page;
        direction=back ? -1 : 1;
        cursor=oldCursor || 0;
        turnTime=0;
        page=targetPage;
        turn.start();
        if (currentStep==="code") simulatePair.start();
        controller.save(currentStep,useHome);
    }
    // Frame 93 is the first visible glass. The list, frost and symbol settle separately.
    property real introTime: 0
    readonly property var glassCurve: Curves.fromPoints([[0,0],[16,.24],[50,.86],[100,1]])
    readonly property var listCurve: Curves.fromPoints([[0,0],[20,.12],[40,.56],[67,.74],[100,.90],[134,1]])
    readonly property var frostCurve: Curves.fromPoints([[0,0],[48,.035],[82,.30],[111,.72],[145,1]])
    readonly property var iconCurve: Curves.fromPoints([[0,0],[163,0],[184,.27],[235,.62],[285,.91],[350,1]])
    readonly property real reveal: Curves.progressAt(glassCurve,introTime/glassCurve.duration)
    readonly property real content: Curves.progressAt(listCurve,introTime/listCurve.duration)
    readonly property real frost: Curves.progressAt(frostCurve,introTime/frostCurve.duration)
    readonly property real symbol: Curves.progressAt(iconCurve,introTime/iconCurve.duration)
    property int langIndex: 0
    property int regionIndex: 0
    readonly property bool moving: ending || (turn.running && progress<.982) || intro.running
    function open(opening) {
        previous=-1; page = opening ? 1 : 0;
        intro.restart();
    }
    NumberAnimation {
        id:intro
        target:win; property:"introTime"; to:win.page ? 350 : 0; duration:350
    }
    // Normalized leading edge of the incoming pill, sampled at 60 fps from frame 235.
    readonly property var timing: Curves.fromPoints([
        [0,0],[17,.018],[50,.067],[83,.151],[133,.33],[183,.523],
        [217,.64],[250,.727],[283,.798],[317,.853],[350,.896],
        [400,.937],[450,.963],[500,.978],[566,.99],[650,.997],[735,1]])
    NumberAnimation {
        id: turn
        target:win; property:"turnTime"; from:0; to:1
        duration:win.timing.duration
    }
    function key(k) {
        if (k===Qt.Key_B && page<=2) { sampleBackup=!sampleBackup; return; }
        if (moving) return;
        var back=k===Qt.Key_Backspace || k===Qt.Key_Escape || k===Qt.Key_Back || k===Qt.Key_Left;
        var ok=k===Qt.Key_Return || k===Qt.Key_Enter || k===Qt.Key_Space || k===Qt.Key_Right;
        var step=k===Qt.Key_Up ? -1 : k===Qt.Key_Down ? 1 : 0;
        if (!page) {
            if (ok) open(true);
            else if (back) Qt.quit();
        } else if (page===1) {
            if (back) open(false);
            else if (ok) {
                language=languages[langIndex];
                regionIndex=Math.max(0,regions.indexOf(region));
                switchTo(2);
            } else langIndex=Math.max(0,Math.min(languages.length-1,langIndex+step));
        } else if (page===2) {
            if (back) { previousPage(); }
            else if (ok) {
                region=regions[regionIndex];
                switchTo(sampleBackup ? 3 : 5);
            } else regionIndex=Math.max(0,Math.min(regions.length-1,regionIndex+step));
        } else if (back) {
            if (currentStep==="paired") {
                paired=false; history=history.slice(0,-1);
            }
            previousPage();
        } else if (currentStep==="pair" && k===Qt.Key_P) {
            switchTo(10);
        } else if (ok) confirm();
        else cursor=Math.max(0,Math.min(Pages.copy[language][currentStep].length-3,cursor+step));
    }
    Item {
        width:1920; height:1080; anchors.centerIn:parent
        scale:Math.min(win.width/1920,win.height/1080)
        focus:true
        Keys.onPressed: {
            event.accepted=true;
            if (!event.isAutoRepeat || event.key===Qt.Key_Up || event.key===Qt.Key_Down) win.key(event.key);
        }
        SetupBackground {
            id: mountain
            anchors.fill: parent
            poster: "../../.preview/screensaver/thumbnails/A63179A7-BC32-4307-89F0-112694889A03.png"
            movie: setupMovie
            player: Component { SetupVideo {} }
        }
        Item {
            anchors.fill:parent
            opacity:1-win.content
            visible:opacity>0
            SetupStamp { x:720; y:374; width:480; height:230 }
            UiText {
                anchors.horizontalCenter:parent.horizontalCenter
                y:968; height:46; verticalAlignment:Text.AlignVCenter
                color:"white"; font.pixelSize:29; font.weight:Font.Medium
                text:win.labels[win.initial][4]
            }
        }
        SetupGlass {
            id: panel
            x:590; y:90; width:740; height:900
            backdrop:mountain; frost:win.frost; glassOpacity:win.reveal
            visible:win.reveal>0 || intro.running
            clip:true
            Repeater {
                model:win.steps.length-3
                Loader {
                    readonly property int number:index+3
                    active:win.page===number || (win.previous===number && win.progress<1)
                    x:win.pageOffset(number)
                    sourceComponent:Component {
                        SetupStep {
                            name:win.steps[index+3]; language:win.language
                            current:win.page===index+3; cursor:win.cursor; turning:win.moving
                            arrival:Math.max(0,1-Math.abs(parent.x)/220)
                        }
                    }
                }
            }
            Repeater {
                model:2
                delegate: Item {
                    id: sheet
                    readonly property bool second:index===1
                    readonly property var entries:second ? win.regions : win.languages
                    readonly property int cursor:second ? win.regionIndex : win.langIndex
                    readonly property bool current:win.page===index+1
                    width:740; height:900
                    x:win.pageOffset(index+1)
                    visible:Math.abs(x)<width
                    opacity:win.content
                    SymbolIcon {
                        x:325; y:57; width:90; height:90
                        symbol:sheet.second ? "globe.americas.fill" : "globe"
                        mode:"mono"
                        ink:"#52bdff"
                        opacity:win.symbol*Math.max(0,1-Math.abs(sheet.x)/190)
                    }
                    UiText {
                        x:120; y:180; height:54; width:500
                        verticalAlignment:Text.AlignVCenter
                        text:win.labels[sheet.second ? win.language : win.initial][sheet.second ? 2 : 1]
                        color:"white"; font.pixelSize:38; font.weight:Font.Bold
                    }
                    Item {
                        id: list
                        x:64; y:244; width:612; height:656
                        clip:true
                        readonly property real contentHeight:18+sheet.entries.length*86+(sheet.second ? 79 : 0)
                        property real scroll:Math.min(Math.max(0,contentHeight-height+24),
                            Math.max(0,sheet.cursor*86+(sheet.second && sheet.cursor ? 79 : 0)-456))
                        Behavior on scroll { enabled:sheet.current && !win.moving; NumberAnimation { duration:220; easing.type:Easing.OutCubic } }
                        // Draw glyphs directly at the window resolution. Fade only edge rows.
                        // Reuse a bounded number of rows. The group label never receives focus.
                        Repeater {
                            model:Math.min(12,sheet.entries.length)
                            delegate:Item {
                                id: row
                                readonly property int slot:index+12*Math.max(0,Math.ceil((Math.floor(list.scroll/86)-2-index)/12))
                                readonly property string entry:sheet.entries[slot] || ""
                                visible:!!entry && y+height>0 && y<list.height
                                opacity:Math.min(1, Math.max(0,(list.height-y-34)/40),
                                                 Math.max(0,(y+height-34)/40))
                                y:18+slot*86+(sheet.second && slot>1 ? 79 : 0)-list.scroll
                                width:612; height:86+groupHeight
                                readonly property int groupHeight:sheet.second && slot===1 ? 79 : 0
                                readonly property bool hot:sheet.current && sheet.cursor===slot
                                z:hot ? 1 : 0
                                UiText {
                                    visible:row.groupHeight>0; x:56; y:22; height:38
                                    verticalAlignment:Text.AlignVCenter
                                    font.pixelSize:29; font.weight:Font.Medium; color:"#abffffff"
                                    text:win.labels[win.language][3]
                                }
                                SetupButton {
                                    anchors.horizontalCenter:parent.horizontalCenter
                                    y:row.groupHeight
                                    highlighted:row.hot; turning:win.moving
                                    label:!row.entry ? "" : sheet.second ? win.name(row.entry) : win.labels[row.entry][0]
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
