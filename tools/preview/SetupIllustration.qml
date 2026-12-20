import QtQuick 2.9
import "../../app/ui"
import "../../app/design/materials"

Item {
    id: art
    property bool remote
    property var strings
    property bool playing
    property real time: 0
    readonly property int stage: Math.min(2,Math.floor(time/2400))
    readonly property real phase: time-stage*2400
    readonly property bool down: phase > 250 && (stage===2 ? phase<1500 :
        phase<480 || (stage===1 && phase>610 && phase<840))
    NumberAnimation on time {
        running:art.playing; from:0; to:7200; duration:7200; loops:Animation.Infinite
    }
    onPlayingChanged: if (!playing) time=0
    Item {
        visible: art.remote
        x:62; y:24; width:616; height:344; clip:true
        Image {
            x:24; y:26; width:170; height:673
            source:"../../.preview/lg-remote-sources/mr25_global.png"
            mipmap:true
            layer.enabled:true
            layer.effect:ShaderEffect {
                property variant source
                fragmentShader:"varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform lowp float qt_Opacity;
                    void main(){gl_FragColor=texture2D(source,qt_TexCoord0)*qt_Opacity*(1.0-smoothstep(.35,.47,qt_TexCoord0.y));}"
            }
            Rectangle {
                x:19; y:121; width:47; height:47; radius:24
                color:"#449addff"; border.color:"#84d7ff"; border.width:3
                scale:art.down ? 0.83 : 1
                Behavior on scale { NumberAnimation { duration:100 } }
                Rectangle {
                    anchors.centerIn:parent; width:parent.width; height:width; radius:width/2
                    border.color:"white"; border.width:2; color:"transparent"
                    scale:art.down ? 1.65 : 1; opacity:art.down ? .92 : 0
                    Behavior on scale { NumberAnimation { duration:210; easing.type:Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration:100 } }
                }
            }
        }
        Rectangle {
            x:222; y:58; width:376; height:212; radius:18
            color:"#192942"; border.width:3; border.color:"#70ffffff"
            Item {
                anchors.fill:parent
                scale:art.stage===1 ? .72 : 1
                opacity:art.stage===2 ? .4 : 1
                Behavior on scale { NumberAnimation { duration:320; easing.type:Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration:260 } }
                Grid {
                    anchors.centerIn:parent; columns:4; spacing:9
                    Repeater {
                        model:12
                        Rectangle {
                            width:75; height:44; radius:8
                            color:["#367ff3","#2dbaa7","#ed7745","#794dd2","#e55d84","#7e899e"][index%6]
                            scale:art.stage===0 && art.phase>320 && index===0 ? 1.16 : 1
                            Behavior on scale { NumberAnimation { duration:180 } }
                            SymbolIcon {
                                anchors.centerIn:parent; width:27; height:25; mode:"mono"
                                symbol:["play.tv.fill","house.fill","bell.fill","moon.fill","video.fill","gear"][index%6]
                            }
                        }
                    }
                }
            }
            Repeater {
                model:2
                Rectangle {
                    width:92; height:143; radius:10; color:"#687992"
                    x:index ? 292 : -8; y:34; opacity:art.stage===1 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration:240 } }
                }
            }
            Rectangle {
                x:art.stage===2 ? 210 : 250; y:12; width:152; height:188; radius:22
                color:"#ee3b526e"; opacity:art.stage===2 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration:240 } }
                Behavior on x { NumberAnimation { duration:300; easing.type:Easing.OutCubic } }
                Grid {
                    anchors.centerIn:parent; columns:2; spacing:6
                    Repeater {
                        model:["power","wifi","moon.fill","airplayaudio","clock.fill","house.fill"]
                        Rectangle {
                            width:61; height:50; radius:19; color:index===0 ? "white" : "#32ffffff"
                            SymbolIcon { anchors.centerIn:parent; symbol:modelData; width:26; height:24; ink:index===0 ? "#122033" : "white"; mode:"mono" }
                        }
                    }
                }
            }
        }
        UiText {
            x:205; width:410; y:288; horizontalAlignment:Text.AlignHCenter
            text:art.strings.gestures[art.stage]; color:"white"; font.pixelSize:27; font.weight:Font.Medium
        }
    }
    Item {
        visible:!art.remote
        x:135; y:42; width:470; height:320
        Rectangle {
            anchors.fill:parent; radius:36; color:"#be162b45"
            border.width:1; border.color:"#44ffffff"
        }
        RoundedImage {
            x:15; y:15; width:440; height:211; radius:24
            source:"../../assets/ui/screen-saver/aerials.jpg"
        }
        Rectangle {
            x:29; y:29; height:40; width:front.width+60; radius:20; color:"#c2ffffff"
            SymbolIcon { x:10; y:7; width:26; height:26; symbol:"video.doorbell.fill"; ink:"#233347"; mode:"mono" }
            UiText { id:front; x:43; anchors.verticalCenter:parent.verticalCenter; font.pixelSize:21; text:art.strings.scenes[0]; color:"#233347" }
        }
        Rectangle {
            x:15; y:240; height:62; width:440; radius:31
            color:art.stage===1 ? "white" : "#32ffffff"
            scale:art.stage===1 && art.down ? .96 : 1
            Behavior on scale { NumberAnimation { duration:120 } }
            Behavior on color { ColorAnimation { duration:180 } }
            SymbolIcon { x:22; y:15; width:32; height:32; mode:"mono"; symbol:"moon.fill"; ink:art.stage===1 ? "#5652df" : "white" }
            UiText { x:74; anchors.verticalCenter:parent.verticalCenter; text:art.strings.scenes[1]; color:art.stage===1 ? "#121526" : "white"; font.pixelSize:25 }
        }
        Rectangle {
            width:382; height:68; radius:34; color:"#f2f4f8ff"
            x:art.stage===2 ? 116 : 166; y:130; opacity:art.stage===2 ? 1 : 0
            Behavior on x { NumberAnimation { duration:400; easing.type:Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration:215 } }
            SymbolIcon { x:22; y:16; width:36; height:36; symbol:"bell.fill"; ink:"#187fea"; mode:"mono" }
            UiText { x:74; anchors.verticalCenter:parent.verticalCenter; text:art.strings.scenes[2]; font.pixelSize:23; color:"#162331"; font.weight:Font.DemiBold }
        }
    }
}
