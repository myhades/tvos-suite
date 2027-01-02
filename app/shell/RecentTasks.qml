import QtQuick 2.9
import QtQuick.Window 2.3
import "../design/motion"
import "../ui"
import "../home/HomeMotion.js" as Motion
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/GlassLighting.js" as Lighting

Item {
    id: switcher
    property string homeId
    signal resumeRequested(var entry)
    signal dismissRequested(var entry)
    signal expansionFinished(var entry)
    property Item homeScene
    property bool coversHome: false
    property Item settingsScene
    readonly property bool showingSettings: tasks.some(function(t){return !!t.settings})
    property var ground: [groundTint, groundTint]
    AppearanceFade { id: appearance; light: switcher.lightAppearance; showing: switcher.visible }
    readonly property color darkTint: Styles.switcher.dark
    readonly property color lightTint: Styles.switcher.light
    readonly property color groundTint: appearance.colorAt(darkTint, lightTint)
    property bool lightAppearance
    property var tasks: []
    // Stable model keeps neighbours' textures alive when a card leaves.
    property var deck: []
    property var ordinals: {
        var result = {}
        for (var i=0; i<tasks.length; ++i) result[tasks[i].id]=i
        return result
    }
    property int removing: -1
    property bool pendingUp: false
    readonly property bool fillingFromLeft: removing>=0 && removing+1<tasks.length
    readonly property real fillProgress: removing<0 ? 0 : Motion.sample(Motion.tasksFill, dismissal.elapsed)
    // Wait only until the incoming card owns the focus. Carry horizontal
    // motion into the lift and let the residual travel settle with the fill.
    readonly property bool ownsFocus: Math.abs(position-selected) <= .5
    readonly property real travel: position + (selected-position)*fillProgress
    readonly property real stackPosition: travel - (fillingFromLeft ? 0 : fillProgress)
    property string origin
    property int selected: 0
    property real position: 0
    property real reveal: 0
    property bool exiting: false
    property var destination: null
    visible: tasks.length>0
    clip: true
    // An external app can still own the display while SAM activates our
    // window. Start the zoom on the first presented frame of the deck.
    property bool awaitingFrame: false
    Connections {
        target: switcher.Window.window
        enabled: switcher.awaitingFrame
        onFrameSwapped: if (switcher.awaitingFrame) {
            switcher.awaitingFrame = false;
            zoomClock.play(Motion.tasksIn.duration);
        }
    }
    function reset() {
        awaitingFrame=false
        zoomClock.stop(); slide.stop(); hideMotion.stop(); dismissal.stop()
        removing=-1; deck=[]; pendingUp=false
        exiting=false; destination=null; tasks=[]; opacity=1
    }
    function present(rows, from) {
        reset(); origin=from
        selected=Math.max(0, rows.map(function(row){return row.id}).indexOf(from))
        position=selected; reveal=0; tasks=rows; deck=rows
        awaitingFrame=!!from && from!==homeId && !!Window.window
        if (awaitingFrame) Window.window.update()
        else zoomClock.play(Motion.tasksIn.duration)
    }
    function dismiss() {
        var entry=tasks[selected]
        if (exiting || removing>=0 || !entry || entry.id===homeId) return
        if (awaitingFrame || zoomClock.running || !ownsFocus) {
            pendingUp=true
            return
        }
        pendingUp=false
        removing=selected
        dismissal.play(Motion.tasksFill.duration)
        dismissRequested(entry)
    }
    function finishDismissal() {
        if (removing<0) return
        dismissal.stop(); slide.stop()
        var rows=tasks.slice()
        rows.splice(removing,1)
        selected=Math.min(removing,rows.length-1)
        position=selected
        removing=-1
        tasks=rows
    }
    MotionClock {
        id: dismissal
        onFinished: switcher.finishDismissal()
    }
    function move(index) {
        if (removing>=0) return
        if (exiting || index<0 || index>=tasks.length || selected===index) return
        pendingUp=false
        selected=index; slide.begin()
    }
    function key(code, backKey, ok, repeat) {
        if (exiting) return
        if (code===Qt.Key_Up) { if (!repeat) dismiss(); return }
        if (removing>=0 && !backKey) return
        if (backKey && !repeat) back()
        else if (ok && !repeat && tasks[selected]) resumeRequested(tasks[selected])
        else if (code===Qt.Key_Left) move(selected+1)
        else if (code===Qt.Key_Right) move(selected-1)
    }
    function expand() {
        if (!tasks[selected]) return
        pendingUp=false
        awaitingFrame=false
        zoomClock.stop(); slide.stop(); destination=tasks[selected]; exiting=true
        zoomClock.fromReveal=reveal
        zoomClock.fromPosition=position
        zoomClock.travelTime=Math.abs(selected-position) > .01 && !Accessibility.reduced ?
            Motion.tasksReturn.duration+17 : 0
        zoomClock.play(zoomClock.travelTime+Motion.tasksOut.duration)
    }
    function exitToHome() { expand() }
    function back() {
        pendingUp=false; finishDismissal()
        if (exiting) return
        var i=tasks.map(function(r){return r.id}).indexOf(origin)
        if (i<0) { toHome(); return }
        selected=i; resumeRequested(tasks[i])
    }
    function toHome() {
        pendingUp=false; finishDismissal()
        if (exiting) return
        var i=tasks.map(function(r){return r.id}).indexOf(homeId)
        if (i>=0) { selected=i; exitToHome(); return }
        awaitingFrame=false; exiting=true; hideMotion.start()
    }
    MotionClock {
        id: zoomClock
        // A new card can spend several refreshes uploading its first textures.
        // Keep a delayed frame from skipping the entire opening movement.
        maxStep: switcher.exiting ? 0 : 33
        property real fromReveal: 1
        property real fromPosition: 0
        property real travelTime: 0
        onElapsedChanged: {
            if (!switcher.exiting) {
                switcher.reveal = Motion.sample(Motion.tasksIn,elapsed)
                return
            }
            var travel = travelTime ? Motion.sample(Motion.tasksReturn,elapsed) : 1
            switcher.position = fromPosition + (switcher.selected-fromPosition)*travel
            switcher.reveal = fromReveal*(1-Motion.sample(Motion.tasksOut,Math.max(0,elapsed-travelTime)))
        }
        onFinished: {
            if (switcher.exiting) switcher.expansionFinished(switcher.destination)
            else if (switcher.pendingUp) switcher.dismiss()
        }
    }
    MotionClock {
        id: slide
        property real velocity: 0
        property real base: 0
        property int frame: 0
        function begin() {
            if (!running) velocity=0
            base=switcher.position; frame=0
            play(1033)
        }
        onElapsedChanged: {
            // Integrate in reference frames, interpolate for the display clock.
            var target=switcher.selected, tick=elapsed*.06
            while (frame<Math.floor(tick)) {
                velocity=Motion.taskVelocity(base,target,velocity)
                base+=velocity
                ++frame
            }
            switcher.position=elapsed>=duration ? target :
                base+(tick-frame)*Motion.taskVelocity(base,target,velocity)
            if (switcher.pendingUp && switcher.ownsFocus) switcher.dismiss()
        }
    }

    SequentialAnimation {
        id:hideMotion
        NumberAnimation { target:switcher; property:"opacity"; to:0; duration:220 }
        ScriptAction { script:switcher.reset() }
    }
    // The backdrop is a linear ramp. A symmetric blur preserves its slope.
    // Composite the endpoints once, avoiding a full-screen blur chain per visit.
    Rectangle {
        id: backdrop
        anchors.fill: parent
        property color topTone: switcher.ground[0]
        property color bottomTone: switcher.ground[1]
        function mix(c) {
            return Qt.tint(switcher.groundTint, Qt.rgba(c.r,c.g,c.b,Styles.switcher.wallpaperMix))
        }
        gradient: Gradient {
            GradientStop { position: 0; color: backdrop.mix(backdrop.topTone) }
            GradientStop { position: 1; color: backdrop.mix(backdrop.bottomTone) }
        }
    }
    MouseArea { anchors.fill:parent; onClicked:switcher.back() }
    ShaderEffectSource {
        id: homeTexture
        visible:false
        sourceItem: switcher.visible && switcher.tasks.some(function(t){return t.id===switcher.homeId}) ? switcher.homeScene : null
        // The opaque switcher already composites the frozen Home card.
        // Restore the live scene underneath before a whole-stack fade.
        hideSource: switcher.coversHome && switcher.opacity === 1
        live:false
        onSourceItemChanged: if (sourceItem) scheduleUpdate()
    }
    ShaderEffectSource {
        id: settingsTexture
        visible: false
        hideSource: true
        sourceItem: switcher.showingSettings ? switcher.settingsScene : null
    }
    function hoverItem() {
        var entry=tasks[selected];
        return entry ? cards.itemAt(deck.indexOf(entry)) : null;
    }
    Repeater {
        id: cards
        // Passing the array itself to Repeater converts every JS property,
        // including the lazy snapshot getter, before the first frame.
        model: switcher.deck.length
        delegate: Loader {
            id: holder
            readonly property var entry: switcher.deck[index] || {}
            readonly property int slot: switcher.ordinals[holder.entry.id] === undefined ? -1 : switcher.ordinals[holder.entry.id]
            readonly property bool lifting: slot>=0 && slot===switcher.removing
            readonly property real cardPosition: lifting ? switcher.travel : switcher.stackPosition
            property real depth: slot-cardPosition-
                (switcher.fillingFromLeft && slot>switcher.removing ? switcher.fillProgress : 0)
            z: 100-index
            readonly property bool inStack: slot>=0 && depth>-1.5 && depth<3
            visible: inStack
            // Keep the delegate itself at the animated position so a lift
            // can take over the slide without changing coordinate spaces.
            x: item ? item.stackX*item.blend + 1920*item.newer*(1-item.blend) : 0
            y: (1080-height)/2 - (lifting ? (1080+height)/2*Motion.sample(Motion.tasksLift,dismissal.elapsed) : 0)
            Image {
                id:picture; visible:false; cache:false
                // Decode one card ahead off-thread. The URLs are reused across
                // sessions, so keep the image here, outside the global cache.
                // One continuous range: switching between two separate
                // visibility bindings can briefly clear and reload the JPEG.
                asynchronous: holder.depth>=3
                readonly property bool needed: holder.slot>=0 && holder.depth>-1.5 && holder.depth<4
                source: needed ? holder.entry.image || '' : ''
                sourceSize:Qt.size(1920,1080)
            }
            // Only the visible stack needs a shader, artwork and a shaped title.
            active: inStack
            sourceComponent: Item {
                id: card
                opacity: (Accessibility.reduced ? switcher.reveal : 1)*(1-Motion.blend(2,3,holder.depth))
                property real older: Math.max(0,holder.depth)
                property real newer: Math.max(0,-holder.depth)
                readonly property real offset: Math.min(3,older)
                readonly property real afterHome: Math.min(1,holder.cardPosition)
                readonly property real frontX: 330
                readonly property real secondX: 139
                // At 1080p the rear card moves from y≈172 to y≈164 during its
                // reveal. Its left edge first peeks out a few pixels to the right.
                readonly property real rear: Math.max(0,offset-2)
                property real size: .75-(.030-.010*afterHome)*Math.min(1,offset)
                                    -(.028+.006*afterHome)*Math.min(1,Math.max(0,offset-1))-.028*rear+.020*Math.min(newer,1)
                property real stackX: holder.slot===0 ? 240+1491*newer :
                    holder.slot===1 && offset>0 ? frontX-223*offset :
                    holder.slot===2 && offset>1 ? Math.max(63,secondX-109*(offset-1)) :
                    newer>0 ? frontX+(1731-frontX)*newer : offset<1 ?
                    frontX+(secondX-frontX)*offset : offset<2 ? secondX+(63-secondX)*(offset-1) :
                    63+10*rear*rear
                property real blend: Accessibility.reduced ? 1 : switcher.reveal
                width:1920*(1+(size-1)*blend); height:width*9/16
                ShaderEffect {
                    anchors.fill:parent
                    property variant surface: holder.entry.id===switcher.homeId ? homeTexture : holder.entry.settings ? settingsTexture : picture
                    property real loaded: holder.entry.id===switcher.homeId || holder.entry.settings || picture.status===Image.Ready ? 1 : 0
                    property real corner:24*card.blend
                    property real edgeAmount:Styles.switcher.cardEdge * card.blend
                    property real edgeOpacity:Styles.switcher.edgeOpacity
                    anchors.margins: -edgeAmount
                    property size dimensions:Qt.size(card.width,card.height)
                    property color groundColor: switcher.groundTint
                    property real recession: card.blend*(.22*Math.min(1,card.older)+.48*Math.min(1,Math.max(0,card.older-1)))
                    fragmentShader:Lighting.contour + "\n" + "varying highp vec2 qt_TexCoord0; uniform sampler2D surface; uniform highp vec2 dimensions;
                        uniform highp float edgeAmount; uniform lowp float edgeOpacity; uniform highp float corner; uniform lowp vec4 groundColor; uniform lowp float recession; uniform lowp float loaded; uniform lowp float qt_Opacity;
                        void main(){
                        highp vec2 p=(qt_TexCoord0-0.5)*(dimensions+2.0*edgeAmount);
                        highp vec2 q=abs(p)-dimensions*0.5+corner;
                        highp float d=roundDistance(q,corner);
                        lowp vec3 rgb=mix(texture2D(surface,p/dimensions+0.5).rgb*loaded,groundColor.rgb,recession);
                        lowp float cover=1.0-smoothstep(-0.5,0.5,d);
                        // Occlude the backdrop outside the snapshot without lifting its blacks.
                        highp float falloff=max(0.0,1.0-max(d,0.0)/max(edgeAmount,0.001));
                        lowp float shade=edgeOpacity*falloff*falloff*min(edgeAmount,1.0);
                        gl_FragColor=vec4(rgb*cover,cover+(1.0-cover)*shade)*qt_Opacity; }"
                }
                Row {
                    x:24*scale; anchors.bottom:parent.top
                    anchors.bottomMargin:(16-1.6*Math.max(0,1-Math.abs(holder.depth-1)))*scale
                    spacing:18
                    visible: holder.entry.id!==switcher.homeId
                    scale:card.width/1440; transformOrigin:Item.BottomLeft
                    Loader {
                        width:96; height:57.6
                        active: card.visible && !!holder.entry.art
                        sourceComponent: AppArtwork { app: holder.entry.art }
                    }
                    UiText {
                        height:56; verticalAlignment:Text.AlignVCenter
                        text:holder.entry.name; color:"white"; font: Style.face(34, Font.Medium)
                        opacity: Math.max(0,1-Math.abs(holder.depth))
                    }
                }
                MouseArea {
                    anchors.fill:parent
                    onClicked: if (!switcher.exiting && switcher.removing<0) { if(holder.slot!==switcher.selected) switcher.move(holder.slot); else switcher.resumeRequested(holder.entry) }
                    onWheel: switcher.move(switcher.selected+(wheel.angleDelta.y<0 ? 1 : -1))
                }
            }
        }
    }
}
