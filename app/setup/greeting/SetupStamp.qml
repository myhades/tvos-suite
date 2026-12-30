import QtQuick 2.9
import "../../ui"
import "../../data/Messages.js" as Messages
import "../../design/motion/Curves.js" as Curves
import "SetupGreetings.js" as Script
import "GreetingTiming.js" as Timing
import "SetupMark.js" as Mark

Item {
    id: welcome
    property Item backdrop
    property bool closing: false
    property real busyFade: 0
    readonly property real closingHint: closing ? fade(2267,2700,closingTime) : 0
    property real closingTime: 0
    property bool started: !closing
    property real writingFade: 1
    property real hintFade: 1
    property string preferred: "en"
    // Prefer the system language and preserve the order of the remaining greetings.
    readonly property var order: Messages.greetingOrder(preferred)
    property int index: 0
    property real intro: closing ? Math.max(0,closingTime-530) : 0
    property real sweep: 0
    readonly property string current: closing ? "welcome-"+preferred : order[index]
    readonly property string following: closing ? current : order[(index+1)%order.length]
    readonly property var word: Script.greetings[current]
    readonly property var nextWord: Script.greetings[following]
    // Background transmittance measured away from the lettering at 25 fps.
    readonly property var lightCurve: Curves.fromPoints([
        [0,0],[80,0],[120,.019],[240,.019],[320,.071],[480,.202],[640,.313],
        [800,.441],[960,.547],[1120,.637],[1280,.730],[1480,.823],
        [1680,.904],[1840,.945],[2000,.980],[2120,.995],[2240,1]])
    // The silhouette, highlights and pen do not start at the same time.
    readonly property var morphCurve: Curves.fromPoints([
        [0,0],[1000,0],[1040,.04],[1080,.22],[1120,.45],[1160,.71],[1200,.93],[1240,1]])
    readonly property var zoomCurve: Curves.fromPoints([
        [0,0],[1200,0],[1240,.01],[1280,.167],[1360,.328],[1440,.46],[1520,.58],
        [1600,.69],[1680,.77],[1760,.84],[1840,.888],[1920,.922],
        [2040,.95],[2200,.972],[2360,.988],[2640,1]])
    // Fallback motion for scripts without a measured opening trajectory.
    readonly property var panCurve: Curves.fromPoints([
        [0,0],[1240,0],[1280,.052],[1320,.128],[1360,.24],[1440,.52],
        [1520,.76],[1600,.94],[1680,1.046],[1760,1.094],[1860,1.125],
        [1960,1.116],[2120,1.075],[2280,1.05],[2440,1.025],[2640,1.006],[2860,1]])
    readonly property var riseCurve: Curves.fromPoints([
        [0,0],[1240,0],[1320,.1],[1440,.46],[1560,.75],[1700,.91],[1930,.99],[2100,1]])
    // Only the opening word is written. Later greetings use the wipe.
    readonly property var writingCurve: closing ? Timing.welcome : Timing.opening(order[0])
    readonly property real penProgress: writingAt(intro)
    readonly property real hintOpacity: Curves.progressAt(Timing.hint,penProgress)
    readonly property real hintMix: sweep > 0 ? Curves.progressAt(Timing.hintSwap,sweep) : 0
    // tvOS, 30 fps. Wipe midpoints at 121, 227, 331, 438, 543 and 649.
    // The first interval includes pen travel. Subsequent intervals include a wipe.
    readonly property int introDuration: writingCurve.duration+244
    readonly property int firstHold: 1230
    readonly property int wipeDuration: 1200
    readonly property int repeatHold: 3525-wipeDuration
    // Keep the resting glint through the lead-in. The light turns fastest
    // as the wipe crosses the middle, independently of the width envelope.
    readonly property var lightTurn: Curves.fromPoints([
        [0,0],[133,0],[200,3/180],[233,6/180],[267,13/180],[300,23/180],
        [367,29/180],[433,38/180],[500,49/180],[533,58/180],[600,85/180],
        [667,103/180],[733,118/180],[800,135/180],[867,147/180],
        [967,160/180],[1067,170/180],[1133,178/180],[1200,1]])
    // Sample the recent path of the pen, so the swell follows the nib
    // through slow turns and settles even after the last point is drawn.
    function writingAt(ms) {
        var t=ms/writingCurve.duration;
        return t>1 ? 1+(ms-writingCurve.duration)*.00016 : Curves.progressAt(writingCurve,t);
    }
    function sample(curve) { return Curves.progressAt(curve,intro/curve.duration); }
    readonly property real light: closing ? 1 : sample(lightCurve)
    readonly property real zoomProgress: closing ? 1 : sample(zoomCurve)
    readonly property bool openingH: !closing && (current==="en" || current==="es" || current==="de")
    readonly property real hProgress: penProgress*word.length/Script.greetings.en.length
    readonly property real zoom: openingH
        ? 1+(Timing.hStartZoom-1)*(1-Curves.progressAt(Timing.hZoom,hProgress/Timing.hZoom.duration))
        : 1+(92*Mark.scale/word.radius-1)*(1-zoomProgress)
    function penOrigin(origin) {
        var x=Mark.centerX-origin.x, y=Mark.centerY-origin.y;
        if (closing) return Qt.point(word.start[0],word.start[1]);
        var travel=openingH ? Curves.progressAt(Timing.hTravel,hProgress/Timing.hTravel.duration)
                            : sample(panCurve);
        return Qt.point(x+(word.start[0]-x)*travel,
                        y+(word.start[1]-y)*(openingH ? travel : sample(riseCurve)));
    }
    function fade(start,end,value) {
        var f=Math.min(1,Math.max(0,(value-start)/(end-start)));
        return f*f*(3-2*f);
    }

    // The background stays live throughout the wipe. Returning from the list
    // restores a settled greeting without replaying the boot logo.
    property bool initialized: false
    onStartedChanged: if (started && initialized && visible) playback.start()
    Component.onCompleted: {
        initialized=true;
        if (started && visible) playback.start();
    }
    function resetPlayback() {
        playback.stop();
        rotation.stop();
        resume.stop();
        index=0;
        sweep=0;
    }
    function replay() {
        resetPlayback();
        intro=0;
        playback.start();
    }
    onVisibleChanged: {
        if (!initialized || !started) return;
        resetPlayback();
        intro=introDuration;
        if (visible) resume.start();
    }
    Timer { id:resume; interval:welcome.repeatHold; onTriggered:rotation.start() }
    SequentialAnimation {
        id: playback
        NumberAnimation { target:welcome; property:"intro"; from:0; to:welcome.introDuration; duration:welcome.introDuration }
        PauseAnimation { duration:welcome.firstHold }
        ScriptAction { script:rotation.start() }
    }
    SequentialAnimation {
        id: rotation
        loops:Animation.Infinite
        NumberAnimation { target:welcome; property:"sweep"; from:0; to:1; duration:welcome.wipeDuration }
        ScriptAction { script:{
            welcome.index=(welcome.index+1)%welcome.order.length;
            welcome.sweep=0;
        } }
        PauseAnimation { duration:welcome.repeatHold }
    }
    Rectangle { anchors.fill:parent; color:"black"; opacity:(1-welcome.light)*welcome.writingFade; visible:opacity>0 }
    // Only the artwork depends on the shader and textures. The timeline,
    // prompts and input stay on the same path even without any artwork.
    Loader {
        anchors.fill: parent
        Component.onCompleted: setSource("SetupInk.qml", {welcome: welcome})
    }
    ActivitySpinner {
        anchors.horizontalCenter:parent.horizontalCenter
        width:44; height:44; y:969
        opacity:welcome.busyFade
        visible:opacity>0
    }
    Repeater {
        model:2
        UiText {
            anchors.horizontalCenter:parent.horizontalCenter
            y:968; height:46; width:1640
            verticalAlignment:Text.AlignVCenter; horizontalAlignment:Text.AlignHCenter
            color:"white"; font:Style.tvBody
            opacity:welcome.closing ? (index===0 ? (1-welcome.busyFade)*welcome.closingHint : 0)
                   : welcome.hintFade*(index===0 ? welcome.hintOpacity*(1-welcome.hintMix) : welcome.hintMix)
            text:index===0 ? welcome.word.hint : welcome.nextWord.hint
        }
    }
}
