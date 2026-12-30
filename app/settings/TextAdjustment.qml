import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: slider
    property bool light
    property var model
    readonly property string key: model.adjustment || "size"
    readonly property var range: Accessibility.range(key)
    readonly property int value: Accessibility.options[key] || range.initial
    readonly property bool reading: key==="size"
    readonly property int ticks: reading ? 9 : 17
    readonly property color ink: light ? "black" : "white"
    readonly property real fraction: Math.min(1,Math.max(0,(value-range.min)/(range.max-range.min)))
    // Each detent lands immediately. The optical change leads the lift by
    // about 100 ms. Repeats extend the hold without restarting either ramp.
    property bool raised: false
    property bool ready: false
    readonly property real center: track.position(fraction)
    property real lift: raised ? 1 : 0
    property real glass: raised && !Accessibility.opaque ? 1 : 0
    Component.onCompleted: ready=true
    onValueChanged: if (ready && visible && !Accessibility.reduced) {
        raised=true
        settle.restart()
    }
    Timer { id: settle; interval: 390; onTriggered: slider.raised=false }
    Behavior on lift {
        NumberAnimation { duration: 230; easing.type: Easing.InOutCubic }
    }
    Behavior on glass {
        NumberAnimation { duration: slider.raised ? 100 : 180; easing.type: Easing.InOutSine }
    }
    UiText {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: explanation.top; anchors.bottomMargin: slider.reading ? 23 : 0
        width:parent.width-190; horizontalAlignment:Text.AlignHCenter
        font: Style.face(slider.reading ? Style.readingSize+36 : 73,Font.Bold)
        fontSizeMode:Text.HorizontalFit; minimumPixelSize:40
        text: slider.model.title; color: slider.ink
    }
    UiText {
        id: explanation
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: track.top; anchors.bottomMargin: slider.reading ? 149 : 146
        width: parent.width - 160
        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
        text: slider.reading ? Ui.text("Apps that support Dynamic Type will adjust to your\npreferred reading size below.") : ""
        height: slider.reading ? implicitHeight : 0
        font: Style.face(Style.noteSize+2,Font.Medium); color: slider.ink; opacity: .8
    }
    Item {
        id: track
        x: 437; y: 620; width: 1046; height: 20
        function position(f) { return 54 + f * (width-108); }
        Shadow {
            shapeW: 98; shapeH: 58; radius: 29
            x: slider.center-shapeW/2-extent; y: (parent.height-shapeH)/2+dy-extent
            dy: 8; blur: 40; strength: .34*(1-slider.glass)
        }
        // Render the rail once, through the same lens for both the fill and
        // the unfilled segment. The curved sides bend the rail back into view.
        ShaderEffect {
            anchors.centerIn: parent
            width: parent.width+16; height: 80
            property size bounds: Qt.size(width,height)
            property real center: slider.center
            property real glass: slider.glass
            property real lift: slider.lift
            property bool light: slider.light
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform lowp float qt_Opacity;
                uniform highp vec2 bounds;
                uniform highp float center;
                uniform highp float lift;
                uniform lowp float glass;
                uniform bool light;
                highp float coverage(highp float distanceToEdge) {
                    return 1.-smoothstep(-.6,.6,distanceToEdge);
                }
                lowp vec4 rail(highp vec2 p) {
                    highp vec2 end=vec2(10.,bounds.x-26.);
                    highp float base=coverage(length(p-vec2(clamp(p.x,end.x,end.y),0.))-10.);
                    highp float fill=coverage(length(p-vec2(clamp(p.x,end.x,center),0.))-10.);
                    lowp float a=base*mix(light ? .16 : .251,light ? .55+.20*glass : .75,fill);
                    return vec4(vec3(light ? 0. : a),a);
                }
                void main() {
                    highp vec2 p=qt_TexCoord0*bounds-vec2(8.,bounds.y*.5);
                    highp float zoom=1.+.19*lift;
                    highp vec2 local=(p-vec2(center,0.))/zoom;
                    highp vec2 radial=local-vec2(clamp(local.x,-20.,20.),0.);
                    highp float r=length(radial);
                    highp float mask=coverage((r-29.)*zoom);
                    if (mask<=0.) { gl_FragColor=rail(p)*qt_Opacity; return; }
                    lowp vec4 lens=vec4(1.);
                    if (glass>0.) {
                        // The flat face transmits the track. Across the thick
                        // bevel the inward ray crosses it again near the lip.
                        highp float bevel=mix(33.,13.,smoothstep(.0,.82,lift));
                        highp float bend=smoothstep(bevel,bevel+13.,r);
                        highp vec2 ray=p-radial*bend*vec2(.98,.92-.15*smoothstep(24.,29.,r));
                        lowp vec4 under=rail(ray);
                        lowp float frost=light ? .33+.125*lift : .12+.10*lift;
                        if (light) frost+=.10*lift*(1.-1.25*under.a);
                        lowp float lip=(1.-smoothstep(.75,2.4,29.-r))*(.14+.86*pow(abs(radial.y)/29.,2.))*lift;
                        lowp float tint=mix(frost,1.,lip);
                        lowp vec4 through=vec4(tint)+under*(1.-tint);
                        lens=mix(lens,through,glass);
                    }
                    gl_FragColor=mix(rail(p),lens,mask)*qt_Opacity;
                }"
        }
        Repeater {
            model: slider.ticks
            Rectangle {
                x: track.position(index/(slider.ticks-1))-width/2
                y: 60; width: 8; height: 8; radius: 4; color: slider.ink; opacity: .3
            }
        }
        UiText {
            visible: slider.key!=="alpha"; anchors.right: parent.left; anchors.rightMargin: 58
            anchors.verticalCenter: parent.verticalCenter; text: "A"; color: slider.ink
            font: Style.face(29, Font.Medium); opacity: .65
        }
        UiText {
            visible: slider.key!=="alpha"; anchors.left: parent.right; anchors.leftMargin: 45
            anchors.verticalCenter: parent.verticalCenter; text: "A"; color: slider.ink
            font: Style.face(78,Font.Medium); opacity: .65
        }
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter; y: 125
            text: slider.reading ? "" : slider.key==="points" ? Ui.text("%1 pt",slider.value) : slider.value+"%"
            color: slider.ink; opacity: .7; font: Style.settingsValue
        }
    }
}
