import QtQuick 2.9
import "../../controlcenter"
import "../../camera"
import "../../design/materials"
import "../../design/materials/MaterialStyles.js" as Styles
import "../../design/motion/Curves.js" as Curves

// Coordinates are in the remote's 214 x 640 artwork, not the setup window.
Item {
    id: touch
    property Item handset
    property real elapsed
    property bool twice
    property real pageOpacity
    readonly property int secondDown: 797
    readonly property int holdRelease: 1880
    readonly property int doubleRelease: secondDown+222
    readonly property int releaseAt: twice ? doubleRelease : holdRelease
    // Both TV layers can be alive mid-turn. Give each its own fixed cue.
    readonly property int resultDelay: Math.max(lift.duration,disappearance.duration)+220
    // 5_25, 336.10. Approach Home from the middle, mirrored for LG.
    readonly property var approach:Curves.fromPoints([
        [0,0],[34,.12],[67,.25],[101,.37],[134,.48],[167,.58],
        [201,.67],[267,.81],[301,.89],[334,.94],[367,1]])
    // Single tap at 329.73. The edge retreats fastest at contact. On lift
    // the disc expands in place as its reflection and shadow disappear.
    readonly property var compression:Curves.fromPoints([
        [0,0],[34,.21],[67,.44],[101,.67],[134,.79],[167,.89],[234,1]])
    readonly property var lift:Curves.fromPoints([
        [0,0],[33,.17],[67,.49],[100,.68],[134,.84],[200,1]])
    readonly property var disappearance:Curves.fromPoints([
        [0,0],[33,.09],[67,.33],[100,.57],[133,.75],[167,.82],
        [200,.90],[234,.96],[270,1]])
    function sample(curve,ms) { return Curves.progressAt(curve,ms/curve.duration) }
    readonly property real distance:1-sample(approach,elapsed-150)
    readonly property real press: {
        if (elapsed>=releaseAt) return 1-sample(lift,elapsed-releaseAt)
        if (!twice) return sample(compression,elapsed-458)
        // The two compressions share the same centre. Release between taps
        // without repeating either the approach or the final fade.
        if (elapsed<640) return sample(compression,(elapsed-458)*1.46)
        if (elapsed<secondDown) return 1-.93*sample(lift,(elapsed-640)*200/(secondDown-640))
        return .07+.93*sample(compression,(elapsed-secondDown)*1.28)
    }
    readonly property real centerX:handset.width*.308+38*distance
    readonly property real centerY:handset.height*.213+26*distance+5*distance*distance
    x:centerX-width/2; y:centerY-height/2
    width:40.2-12.1*press; height:width
    opacity:pageOpacity * sample(lift,(elapsed-128)*2.1) * (1-sample(disappearance,elapsed-releaseAt))
    visible:opacity>0

    // A fixed patch keeps the two texture passes registered during both taps.
    CameraBackdrop {
        id: patch
        picture:touch.handset
        pictureReady:touch.visible
        sampleRect:Qt.rect(32,100,112,106)
        spread:Styles.remoteTouch.blurSpread
    }
    Shadow {
        shapeW:touch.width; shapeH:shapeW; radius:shapeW/2
        blur:12-4*touch.press; dy:4-2*touch.press; strength:.49
    }
    CenterSurface {
        anchors.fill:parent
        material:Styles.remoteTouch
        start:Qt.point(touch.x,touch.y)
        end:Qt.point(touch.x+width,touch.y+height)
        sharp:patch.sharp; soft:patch.soft
        sampleRect:patch.sampleRect
        // Mix the two passes to keep the printed Home mark legible.
        sampleMix:1; sampled:false; blurProgress:.68
    }
}
