import QtQuick 2.9
import "tutorial"
import "../design/motion/Curves.js" as Curves
import "../design/materials/GlassLighting.js" as Lighting

Item {
    id: art
    property Item surface
    property real pageTime
    property real panelOffset
    property int familyHeight
    property bool remote
    property bool active
    property int lesson
    property var strings
    property bool pressed
    // 5_25, 327.694 s. Measure the colour away from the remote separately
    // from the moving lower edge. The two settle at different rates.
    readonly property var shadeCurve: Curves.fromPoints([
        [0,0],[33,.026],[67,.109],[100,.225],[134,.366],[167,.47],
        [200,.57],[267,.755],[334,.86],[400,.918],[501,.967],[640,1]])
    readonly property var edgeCurve: Curves.fromPoints([
        [0,0],[33,.073],[67,.177],[100,.323],[134,.406],[167,.5],
        [200,.594],[267,.74],[334,.823],[400,.906],[501,.958],[640,1]])
    readonly property real progress:remote ? Curves.progressAt(shadeCurve,tour/shadeCurve.duration)
                                           : 1
    readonly property real edge:Curves.progressAt(edgeCurve,tour/edgeCurve.duration)
    // Returning needs a short pickup and a soft landing on the introduction.
    // Reversing the measured entrance leaves almost all movement until the end.
    property real tour:0
    property real moreTime:0
    function travel(anim, position, end) {
        if (anim.running && anim.to===end) return;
        anim.stop();
        if (end===position) return;
        anim.to=end;
        var returning=end===0;
        var rate=returning ? (anim===introClock ? .79 : .72) : 1;
        anim.duration=Math.max(1,Math.round(Math.abs(end-position)*rate));
        anim.easing.type=returning ? Easing.Bezier : Easing.Linear;
        if (returning) anim.easing.bezierCurve=anim===introClock ?
            [.23,.34,.23,.90,1,1] : [.19,.61,.32,1,1,1];
        anim.start();
    }
    onLessonChanged: {
        if (lesson && (!tour || introClock.to===0)) {
            returnToIntro.stop();
            showLesson.start();
        } else if (!lesson) {
            showLesson.stop();
            returnToIntro.start();
        }
        travel(introClock,tour,lesson ? edgeCurve.duration : 0);
        travel(moreClock,moreTime,lesson===3 ? liftCurve.duration : 0);
    }
    NumberAnimation { id:introClock; target:art; property:"tour" }
    NumberAnimation { id:moreClock; target:art; property:"moreTime" }
    // Remote top edge at 51.95 s in the setup recording, approximately 2x.
    readonly property var liftCurve: Curves.fromPoints([
        [0,0],[40,.197],[73,.306],[106,.42],[139,.518],[173,.606],[206,.679],
        [239,.741],[273,.793],[306,.834],[339,.871],[373,.896],[406,.922],
        [439,.938],[473,.948],[506,.964],[539,.969],[573,.98],[606,.984],[673,.99],[773,1]])
    readonly property real more:Curves.progressAt(liftCurve,moreTime/liftCurve.duration)
    readonly property real seam:remote ? 696-96*edge-36*more
                                       : familyHeight
    property int tutorialDirection
    property real hideHeading:0
    property real hideButtons:0
    property real screenInk:0
    property real arrowInk:0
    ParallelAnimation {
        id:showLesson
        NumberAnimation { target:art; property:"hideHeading"; to:1; duration:225; easing.type:Easing.InOutSine }
        NumberAnimation { target:art; property:"hideButtons"; to:1; duration:205; easing.type:Easing.InOutSine }
        SequentialAnimation {
            PauseAnimation { duration:104 }
            NumberAnimation { target:art; property:"screenInk"; to:1; duration:450; easing.type:Easing.InOutSine }
        }
        NumberAnimation { target:art; property:"arrowInk"; to:1; duration:300; easing.type:Easing.InOutSine }
    }
    ParallelAnimation {
        id:returnToIntro
        NumberAnimation { target:art; property:"screenInk"; to:0; duration:194; easing.type:Easing.InOutSine }
        NumberAnimation { target:art; property:"arrowInk"; to:0; duration:120; easing.type:Easing.InOutSine }
        SequentialAnimation {
            PauseAnimation { duration:162 }
            NumberAnimation { target:art; property:"hideHeading"; to:0; duration:240; easing.type:Easing.InOutSine }
        }
        SequentialAnimation {
            PauseAnimation { duration:184 }
            NumberAnimation { target:art; property:"hideButtons"; to:0; duration:220; easing.type:Easing.InOutSine }
        }
    }
    Item {
        width:parent.width; height:art.remote ? 696 : art.familyHeight
        opacity:art.progress
        layer.enabled:true
        // The remote's shade is a uniform tint. Only Home Controls has
        // artwork in this layer. The contour and seam still run at full size.
        layer.textureSize:art.remote ? Qt.size(1,1) : Qt.size(width*2,height*2)
        layer.effect:ShaderEffect {
            property variant source
            property real extent:art.remote ? 696 : art.familyHeight
            property real cut:art.seam
            property real offsetX:art.panelOffset
            property real rimExtent:art.surface ? art.surface.rimExtent : 0
            fragmentShader:"
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform highp float extent;
                uniform highp float cut;
                uniform highp float offsetX;
                uniform highp float rimExtent;
                uniform lowp float qt_Opacity;
                "+Lighting.shader+"
                void main(){
                    highp vec2 p=qt_TexCoord0*vec2(740.,extent)-vec2(370.,450.);
                    // Keep the artwork inside the fixed highlight band. Only
                    // the moving page's exposed corners use the full radius.
                    highp vec2 panel=p+vec2(offsetX,0.);
                    // Keep the full antialiasing ramp inside the rim.
                    highp float d=continuousContour(abs(panel)-vec2(281.,361.),vec2(89.),vec2(3.),sign(panel)).z+rimExtent+.5;
                    if (abs(p.x)>281. && p.y < -361.)
                        d=max(d,continuousContour(abs(p)-vec2(281.,361.),vec2(89.),vec2(3.),sign(p)).z);
                    d=max(d,qt_TexCoord0.y*extent-cut);
                    gl_FragColor=texture2D(source,qt_TexCoord0)*clamp(.5-d,0.,1.)*qt_Opacity;
                }"
        }
        Rectangle {
            anchors.fill:parent; color:"#78021627"
            // The incoming tint settles after the slide. On exit most of the
            // panel is already clipped by 400 ms, so fade while it is visible.
            readonly property real fade:Math.min(1,art.pageTime/(art.active ? 740 : 410))
            readonly property real mixAmount:fade*fade*(3-2*fade)
            opacity:art.remote ? 1 : art.active ? mixAmount : 1-mixAmount
        }
        Loader {
            readonly property real inset:56
            x:parent.width-width-inset
            y:inset
            active: !art.remote
            sourceComponent:Rectangle {
                // Capture of ControlCenter's Home tab, cropped to the TV's upper right.
                width:704; height:324
                radius:9; color:"#111316"; border.width:2; border.color:"#60656b"
                Image {
                    anchors.top:parent.top; anchors.right:parent.right; anchors.margins:6
                    width:698; height:305
                    source:"assets/home-controls.jpg"; smooth:true; mipmap:true; asynchronous:true
                }
            }
        }
    }
    Loader {
        anchors.fill:parent; active:art.remote
        sourceComponent:SetupRemoteTutorial {
            lesson:art.lesson
            pressed:art.pressed
            tutorialDirection:art.tutorialDirection
            current:art.active
            progress:art.progress
            time:art.tour
            screenInk:art.screenInk
            arrowInk:art.arrowInk
            more:art.more
            moreTime:art.moreTime
            seam:art.seam
            surface:art.surface
            strings:art.strings
        }
    }
}
