import QtQuick 2.9
import "controls"
import "../ui"
import "../design/motion"

Item {
    id:sheet
    property Item backdrop
    property string title
    property string body
    property bool opened:false
    signal closed()
    Component.onCompleted:opened=true
    opacity:opened ? 1 : 0
    Behavior on opacity {
        NumberAnimation {
            duration:sheet.opened ? 290 : 260; easing.type:Easing.InOutSine
            onRunningChanged:if (!running && !sheet.opened) sheet.closed()
        }
    }
    function scroll(direction) {
        var offset=slide.running ? slide.to : textColumn.y;
        slide.stop();
        slide.to=Math.max(Math.min(0,viewport.height-textColumn.height),Math.min(0,offset-direction*400));
        slide.start();
    }
    SetupGlass {
        x:510; y:70; width:900; height:940
        backdrop:sheet.backdrop
        id:glass
        Item {
            id:viewport
            anchors.fill:parent; anchors.margins:80; anchors.topMargin:82
            clip:true
            Column {
                id:textColumn
                width:parent.width; spacing:36
                FocusScroll { id:slide; target:textColumn; property:"y" }
                UiText {
                    width:parent.width; wrapMode:Text.Wrap; text:sheet.title
                    font:Style.face(32,Font.Bold); color:"white"
                }
                UiText {
                    width:parent.width; wrapMode:Text.Wrap; text:sheet.body; textFormat:Text.PlainText
                    font:Style.face(26,Font.Medium,-.07); color:"#b5ffffff"
                    lineHeightMode:Text.FixedHeight; lineHeight:32
                }
            }
            // Fade only the edges against the glass. Keep all glyphs at window resolution.
            Repeater {
                model:2
                ShaderEffect {
                    width:viewport.width; height:62
                    y:index ? viewport.height-height : 0
                    property variant source:glass.surface
                    property bool lowerEdge:index===1
                    opacity:Math.min(1,Math.max(0,(lowerEdge ? textColumn.height+textColumn.y-viewport.height : -textColumn.y)/48))
                    visible:opacity>0
                    fragmentShader:"
                        varying highp vec2 qt_TexCoord0;
                        uniform sampler2D source;
                        uniform bool lowerEdge;
                        uniform lowp float qt_Opacity;
                        void main() {
                            highp vec2 p=vec2(80.,lowerEdge ? 798. : 82.)+qt_TexCoord0*vec2(740.,62.);
                            highp float t=lowerEdge ? qt_TexCoord0.y : 1.-qt_TexCoord0.y;
                            gl_FragColor=texture2D(source,p/vec2(900.,940.))*smoothstep(0.,1.,t)*qt_Opacity;
                        }"
                }
            }
        }
    }
}
