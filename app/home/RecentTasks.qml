import QtQuick 2.9
import "../design/motion"
import "../ui"
import QtGraphicalEffects 1.0
import "HomeMotion.js" as Motion
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/GlassLighting.js" as Lighting

Item {
    id: switcher
    property string homeId
    signal resumeRequested(var entry)
    signal expansionFinished(var entry)
    property Item homeScene
    property Item settingsScene
    readonly property bool showingSettings: tasks.some(function(t){return !!t.settings})
    property var ground
    readonly property color groundTint: lightAppearance ? Styles.switcher.light : Styles.switcher.dark
    property bool lightAppearance
    property var tasks: []
    property string origin
    property int selected: 0
    property real position: 0
    property real reveal: 0
    property bool exiting: false
    property var destination: null
    visible: tasks.length>0
    clip: true
    function reset() {
        zoomClock.stop(); slide.stop(); hideMotion.stop()
        exiting=false; destination=null; tasks=[]; opacity=1
    }
    function present(rows, from) {
        reset(); origin=from
        selected=Math.max(0, rows.map(function(row){return row.id}).indexOf(from))
        position=selected; reveal=0; tasks=rows
        zoomClock.play(Motion.tasksIn.duration)
    }
    function move(index) {
        if (exiting || index<0 || index>=tasks.length || selected===index) return
        selected=index; slide.begin()
    }
    function key(code, backKey, ok, repeat) {
        if (exiting) return
        if (backKey && !repeat) back()
        else if (ok && !repeat && tasks[selected]) resumeRequested(tasks[selected])
        else if (code===Qt.Key_Left) move(selected+1)
        else if (code===Qt.Key_Right) move(selected-1)
    }
    function expand() {
        if (!tasks[selected]) return
        zoomClock.stop(); slide.stop(); destination=tasks[selected]; exiting=true
        zoomClock.fromReveal=reveal
        if (position!==selected) slide.begin()
        zoomClock.play(Motion.tasksOut.duration)
    }
    function exitToHome() { expand() }
    function back() {
        if (exiting) return
        var i=tasks.map(function(r){return r.id}).indexOf(origin)
        if (i<0) { toHome(); return }
        selected=i; resumeRequested(tasks[i])
    }
    function toHome() {
        if (exiting) return
        var i=tasks.map(function(r){return r.id}).indexOf(homeId)
        if (i>=0) { selected=i; exitToHome(); return }
        exiting=true; hideMotion.start()
    }
    MotionClock {
        id: zoomClock
        property real fromReveal: 1
        onElapsedChanged: switcher.reveal = switcher.exiting ?
            fromReveal*(1-Motion.sample(Motion.tasksOut,elapsed)) : Motion.sample(Motion.tasksIn,elapsed)
        onFinished: if (switcher.exiting) switcher.expansionFinished(switcher.destination)
    }
    MotionClock {
        id: slide
        property real startPosition
        function begin() { stop(); startPosition=switcher.position; play(Motion.tasksSlide.duration) }
        onElapsedChanged: switcher.position=startPosition+(switcher.selected-startPosition)*Motion.sample(Motion.tasksSlide,elapsed)
    }

    SequentialAnimation {
        id:hideMotion
        NumberAnimation { target:switcher; property:"opacity"; to:0; duration:220 }
        ScriptAction { script:switcher.reset() }
    }
    Rectangle { anchors.fill:parent; color:switcher.groundTint }
    Loader {
        anchors.fill: parent; active: switcher.visible; opacity: Styles.switcher.wallpaperMix
        sourceComponent: FastBlur {
            source: ShaderEffectSource {
                width: 96; height: 54; smooth: true
                sourceItem: Rectangle {
                    width: 96; height: 54
                    gradient: Gradient {
                        GradientStop { position:0; color:switcher.ground[0] }
                        GradientStop { position:1; color:switcher.ground[1] }
                    }
                }
            }
            radius: Styles.switcher.blur
        }
    }
    MouseArea { anchors.fill:parent; onClicked:switcher.back() }
    ShaderEffectSource {
        id: homeTexture
        visible:false
        sourceItem: switcher.visible && switcher.tasks.some(function(t){return t.id===switcher.homeId}) ? switcher.homeScene : null
        live:false
        onSourceItemChanged: if (sourceItem) scheduleUpdate()
    }
    ShaderEffectSource {
        id: settingsTexture
        visible: false
        hideSource: true
        sourceItem: switcher.showingSettings ? switcher.settingsScene : null
    }
    Repeater {
        model: switcher.tasks
        delegate: Item {
            id: card
            property real depth: index-switcher.position
            property real older: Math.max(0,depth)
            property real newer: Math.max(0,-depth)
            readonly property real offset: Math.min(3,older)
            readonly property real afterHome: Math.min(1,switcher.position)
            readonly property real frontX: 240+88*afterHome
            readonly property real secondX: 106+32*afterHome
            // At 1080p the rear card moves from y≈172 to y≈164 during its
            // reveal. Its left edge first peeks out a few pixels to the right.
            readonly property real rear: Math.max(0,offset-2)
            property real size: .75-(.034-.014*afterHome)*Math.min(1,offset)
                                -(.028+.006*afterHome)*Math.min(1,Math.max(0,offset-1))-.028*rear+.012*Math.min(newer,1)
            property real stackX: newer>0 ? frontX+(1734-frontX)*newer : offset<1 ?
                frontX+(secondX-frontX)*offset : offset<2 ? secondX+(64-secondX)*(offset-1) : 64+10*rear*rear
            property real blend: switcher.reveal
            width:1920*(1+(size-1)*blend); height:width*9/16
            // Older cards unfold from behind the opening card. The newer
            // neighbour stays off its right edge until the stack opens.
            x:stackX*blend + 1920*newer*(1-blend)
            y:(1080-height)/2
            z: 100-index
            visible: depth>-1.5 && depth<3
            opacity: 1-Motion.blend(2,3,depth)
            Image {
                id:picture; visible:false; anchors.fill:parent; cache:false
                source:card.visible ? modelData.image || '' : ''
                sourceSize:Qt.size(1920,1080)
            }
            ShaderEffect {
                anchors.fill:parent
                property variant surface: modelData.id===switcher.homeId ? homeTexture : modelData.settings ? settingsTexture : picture
                property real loaded: modelData.id===switcher.homeId || modelData.settings || picture.status===Image.Ready ? 1 : 0
                property real corner:24*card.blend
                property real edgeAmount:Styles.switcher.cardEdge * card.blend
                property real edgeOpacity:Styles.switcher.edgeOpacity
                property size dimensions:Qt.size(width,height)
                property color groundColor: switcher.groundTint
                property real recession: card.blend*(.22*Math.min(1,card.older)+.48*Math.min(1,Math.max(0,card.older-1)))
                fragmentShader:Lighting.contour + "\n" + "varying highp vec2 qt_TexCoord0; uniform sampler2D surface; uniform highp vec2 dimensions;
                    uniform highp float edgeAmount; uniform lowp float edgeOpacity; uniform highp float corner; uniform lowp vec4 groundColor; uniform lowp float recession; uniform lowp float loaded; uniform lowp float qt_Opacity;
                    void main(){ highp vec2 q=abs(qt_TexCoord0-0.5)*dimensions-dimensions*0.5+corner;
                    highp float d=roundDistance(q,corner);
                    lowp vec3 rgb=mix(texture2D(surface,qt_TexCoord0).rgb*loaded,groundColor.rgb,recession);
                    lowp float outer=1.0-smoothstep(-0.8,0.1,d);
                    lowp float inner=1.0-smoothstep(-0.8,0.1,d+edgeAmount);
                    gl_FragColor=vec4(rgb*inner,inner+(outer-inner)*edgeOpacity)*qt_Opacity; }"
            }
            Row {
                x:24*scale; anchors.bottom:parent.top
                anchors.bottomMargin:(16-1.6*Math.max(0,1-Math.abs(card.depth-1)))*scale
                spacing:18
                visible: modelData.id!==switcher.homeId
                scale:card.width/1440; transformOrigin:Item.BottomLeft
                Loader {
                    width:96; height:57.6
                    active: card.visible && !!modelData.art
                    sourceComponent: AppArtwork { app: modelData.art }
                }
                UiText {
                    height:56; verticalAlignment:Text.AlignVCenter
                    text:modelData.name; color:"white"; font.pixelSize:34; font.weight:Font.Medium
                    opacity: Math.max(0,1-Math.abs(card.depth))
                }
            }
            MouseArea {
                anchors.fill:parent
                onClicked: if (!switcher.exiting) { if(index!==switcher.selected) switcher.move(index); else switcher.resumeRequested(modelData) }
                onWheel: switcher.move(switcher.selected+(wheel.angleDelta.y<0 ? 1 : -1))
            }
        }
    }
}
