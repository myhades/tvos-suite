import QtQuick 2.9
import "../../ui"
import "../controls"
import "../../home"
import "../../home/HomeMotion.js" as Motion
import "../../design/materials"
import "../../design/motion"

Item {
    id: demo
    property int lesson
    property bool current
    property bool pressed
    property real progress
    property real time
    property Item surface
    property var strings

    property int tutorialDirection
    // Go straight to the TV lesson. Only the clickpad lesson raises the remote.
    readonly property real lower:ramp(time,0,640)
    property real screenInk
    property real arrowInk
    function ramp(value, start, end) {
        var t=Math.max(0,Math.min(1,(value-start)/(end-start)));
        return t*t*(3-2*t);
    }

    property real more
    property real moreTime
    readonly property real tvExit:ramp(moreTime,0,245)
    // Reset behind the handset, never while the TV is fading back in.
    onTvExitChanged: if (tvExit===1) switchTime=0
    readonly property var settingsArt:({tile:Qt.resolvedUrl("../../../assets/ui/settings.png"),tileGradient:"settings"})
    property real seam
    // Only the two TV demonstrations use switchPage. Learn More has
    // its own clock and leaves the App Switcher underneath it.
    property int shown: 1
    readonly property int caption:moreTime>=240 ? 3 : shown
    property int direction: 1
    property real turn: 590
    readonly property real elapsed: loop.elapsed

    // Keep the last frame of each TV layer until the incoming layer covers
    // it. Resetting the shared clock on Back used to expose the bare wallpaper.
    property real controlTime: 0
    property real switchTime: 0
    onElapsedChanged: {
        if (shown===1) controlTime=elapsed
        if (shown===2) switchTime=elapsed
    }
    // Change the demo clock only when the new caption takes over. Reversing
    // a pending turn must not restart the action that is still on screen.
    readonly property int activeDemo:current && lesson>0 && lesson<3 && time>=640 && moreTime===0 ? shown : 0
    onActiveDemoChanged: {
        if (!activeDemo) { loop.stop(); return }
        if (activeDemo===1) controlTime=0
        else switchTime=0
        loop.play(10500)
    }
    onLessonChanged: {
        switchPage.stop()
        if (lesson===3 || !lesson) {
            shown=lesson===3 ? 2 : 1
            turn=590
        } else if (lesson===shown) {
            if (turn<185) {
                switchPage.to=0
                switchPage.duration=Math.round(turn*815/590)
                switchPage.start()
            }
        } else {
            direction=lesson>shown ? 1 : -1
            turn=0
            switchPage.to=590
            switchPage.duration=815
            switchPage.start()
        }
    }
    NumberAnimation {
        id:switchPage
        target:demo; property:"turn"
    }
    onTurnChanged: if (turn>=185 && lesson && lesson<3 && shown!==lesson) shown=lesson
    // Holding the key and waiting for the result can leave only the 30 Hz
    // background repainting. Count real time across those gaps, not vsyncs.
    MotionClock {
        id:loop
        interval:elapsed>=3000 && elapsed<9920 ? 9920-elapsed : 1
        onFinished:if (demo.activeDemo) play(10500)
    }
    readonly property bool twice:shown===2
    readonly property real oldPage:turn<185 ? 1-ramp(turn,30,185) : 1
    // Fade any in-progress demonstration back to the neutral screen as
    // the TV retreats. Its content must not reset on the Back key frame.
    readonly property real detail:ramp(time,422,640)
    readonly property int controlCue:touch.holdRelease+touch.resultDelay
    readonly property int switchCue:touch.doubleRelease+touch.resultDelay
    readonly property real result:detail*ramp(controlTime,controlCue,controlCue+390)*(1-ramp(controlTime,9920,10380))

    Item {
        width:740; height:demo.seam; clip:true
        Rectangle {
            x:65; y:50-48*(1-demo.lower)
            scale:1-.32*demo.tvExit
            width:610; height:346; radius:3
            color:"#151719"; border.width:1; border.color:"#536572"
            opacity:demo.screenInk*(1-demo.tvExit)
            layer.enabled:true
            layer.smooth:true
            Item {
                anchors.fill:parent; anchors.margins:3; clip:true
                Image { anchors.fill:parent; source:"../assets/tutorial-tourbase.jpg"; mipmap:true; asynchronous:true }
                // Keep the mountain fixed. Only the upper-right controls move.
                ShaderEffect {
                    anchors.fill:parent
                    property real opened:demo.result
                    visible:opened>0
                    property variant source:Image {
                        visible:false; source:"../assets/tutorial-center.jpg"; mipmap:true; asynchronous:true
                    }
                    fragmentShader:"
                        varying highp vec2 qt_TexCoord0;
                        uniform sampler2D source;
                        uniform highp float opened;
                        uniform lowp float qt_Opacity;
                        void main(){
                            highp vec2 uv=qt_TexCoord0;
                            highp float panel=smoothstep(.64,.73,uv.x)*(1.-smoothstep(.54,.65,uv.y));
                            highp vec2 local=uv+(uv-vec2(.96,.04))*.15*panel*(1.-opened);
                            gl_FragColor=texture2D(source,local)*opened*qt_Opacity;
                        }"
                }
                // Crossfade the entire TV picture, including the cards. The
                // switcher opens on Home and never selects a different app.
                Item {
                    anchors.fill:parent
                    opacity:demo.shown===1 ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration:315; easing.type:Easing.InOutSine } }
                    layer.enabled:true
                    Item {
                        id:homeFrame
                        width:1920; height:1080; scale:parent.width/width; transformOrigin:Item.TopLeft
                        Image { id:wall; anchors.fill:parent; source:"../assets/tutorial-tourbase.jpg"; mipmap:true; asynchronous:true }
                        Glass {
                            x:50; y:784; width:1820; height:230
                            sharpA:wall; frostA:wall; sharpB:wall; frostB:wall
                        }
                        AppArtwork { x:90; y:824; width:250; height:150; app:demo.settingsArt }
                        // Only the Home snapshot has the passive status pill.
                        Item {
                            x:parent.width-width-50; y:50; height:60; width:timeLabel.implicitWidth+84
                            StatusGlass { anchors.fill:parent; scene:wall; origin:Qt.point(parent.x,parent.y) }
                            UiText {
                                id:timeLabel
                                x:20; anchors.verticalCenter:parent.verticalCenter
                                font:Style.homeClock
                                color:Qt.rgba(1,1,1,.60); text:"9:41 AM"
                            }
                            RoundedImage {
                                anchors.right:parent.right; anchors.rightMargin:6
                                anchors.verticalCenter:parent.verticalCenter
                                width:48; height:48; radius:24
                                source:"../../../assets/ui/profile-avatar.png"
                            }
                        }
                    }
                    Loader {
                        // Prepare once during the gesture. Keep the frozen Home
                        // texture through repeats and backtracking in this lesson.
                        active:false
                        asynchronous:demo.switchTime<demo.switchCue
                        readonly property bool requested:demo.shown===2 && demo.lesson===2
                        onRequestedChanged:if (requested) active=true
                        enabled:false
                        width:1920; height:1080; scale:parent.width/width; transformOrigin:Item.TopLeft
                        opacity:demo.switchTime>=demo.switchCue ? 1-demo.ramp(demo.switchTime,9920,10380) : 0
                        source: "../../shell/RecentTasks.qml"
                        onLoaded: {
                            item.homeId="home"; item.homeScene=homeFrame; item.ground=["#193d54","#05538b"];
                            item.tasks=[{id:"home",name:""},{id:"settings",image:Qt.resolvedUrl("../assets/tutorial-settings.jpg"),
                                         name:Ui.text("Launcher Settings"), art:demo.settingsArt}];
                            item.deck=item.tasks;
                            item.reveal=Qt.binding(function(){return Motion.sample(Motion.tasksIn,Math.max(0,demo.switchTime-demo.switchCue));});
                        }
                    }
                }
            }
        }
        Image {
            id:handsetArt
            width:214; height:640
            visible:false; source:"../assets/magic-remote.png"; mipmap:true; asynchronous:true
        }
        ShaderEffect {
            id: remote
            x:263; y:271+46*demo.lower-258*demo.more
            transformOrigin:Item.Top
            scale:.88+.12*demo.lower+.165*demo.more
            width:handsetArt.width; height:handsetArt.height
            property variant source:handsetArt
            property real tutorial:demo.progress
            fragmentShader:"
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform lowp float qt_Opacity;
                uniform highp float tutorial;
                void main(){
                    highp vec2 uv=qt_TexCoord0;
                    lowp float mask=mix(1.-smoothstep(.55,.75,uv.y),1.,tutorial);
                    gl_FragColor=texture2D(source,uv)*mask*qt_Opacity;
                }"
            SetupRemotePress {
                id:touch
                handset:handsetArt
                elapsed:demo.elapsed
                twice:demo.twice
                pageOpacity:demo.caption===3 ? 0 : demo.detail*demo.oldPage*(1-demo.tvExit)
            }
        }
        Repeater {
            model:2
            GlassChevronMask {
                readonly property bool isLeft:index===0
                readonly property bool available:isLeft ? demo.caption>1 : demo.caption<3
                readonly property bool down:demo.tutorialDirection===(isLeft ? -1 : 1)
                property real squeeze:down ? 1 : 0
                Behavior on squeeze { NumberAnimation { duration:down ? 100 : 138; easing.type:Easing.InOutSine } }
                x:(isLeft ? 35 : 705)-width/2; y:346-height/2
                source:demo.surface
                sampleArea:Qt.rect(x/740,y/900,width/740,height/900)
                property real presence:available ? 1 : 0
                Behavior on presence { NumberAnimation { duration:162; easing.type:Easing.InOutSine } }
                opacity:demo.arrowInk*presence
                rotation:isLeft ? -90 : 90
                transform:Scale {
                    origin.x:27; origin.y:10.5
                    xScale:.926-.18*squeeze
                    yScale:1-.20*squeeze
                }
            }
        }
    }
    Item {
        y:demo.seam; width:740; height:900-y; clip:true
        opacity:demo.ramp(demo.time,332,640)
        Column {
            id:lessonText
            readonly property var words:demo.caption===3 ? demo.strings.learnMore :
                demo.caption===2 ? demo.strings.switchLesson : demo.strings.controlLesson
            readonly property real shift:demo.moreTime>0 ?
                (demo.moreTime<240 ? -135*demo.ramp(demo.moreTime,0,200) : 480*(1-demo.more)) :
                demo.turn<185 ? -135*demo.ramp(demo.turn,0,162) :
                138*Math.pow(1-demo.ramp(demo.turn,185,590),2)
            width:640; x:50+(demo.moreTime>0 ? 1 : demo.direction)*shift
            y:30+15*(1-parent.opacity); spacing:10
            opacity:demo.moreTime>0 ? (demo.caption===3 ? demo.ramp(demo.moreTime,267,416) : 1-demo.ramp(demo.moreTime,0,170)) :
                demo.turn<185 ? 1-demo.ramp(demo.turn,60,158) : demo.ramp(demo.turn,245,426)
            UiText {
                width:parent.width; horizontalAlignment:Text.AlignHCenter
                text:parent.words[0]; font: Style.face(30, Font.Bold); color:Style.setupHeading
            }
            SetupBody {
                instruction:true; surface:demo.surface
                panelPosition:Qt.point(parent.x,demo.seam+parent.y+y)
                width:parent.width; horizontalAlignment:Text.AlignHCenter
                text:parent.words[1]
            }
        }
        SetupButton {
            x:lessonText.x+(lessonText.width-width)/2
            y:parent.height-height-36
            surface:demo.surface
            visible:demo.caption===3
            opacity:lessonText.opacity
            highlighted:demo.current
            pressed:demo.pressed
            label:demo.strings.remote[2]
        }
        Row {
            anchors.horizontalCenter:parent.horizontalCenter; y:240; spacing:12
            opacity:1-demo.ramp(demo.moreTime,0,190)
            Repeater {
                model:3
                Rectangle {
                    width:9; height:9; radius:5; color:"white"
                    opacity:demo.shown===index+1 ? 1 : .36
                    Behavior on opacity { NumberAnimation { duration:145 } }
                }
            }
        }
    }
}
