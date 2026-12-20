import QtQuick 2.9
import "../../app/setup"
import "../../app/ui"
import "SetupPages.js" as Pages

Item {
    id: step
    property string name
    property string language
    property int cursor
    property bool current
    property bool turning
    readonly property var strings: Pages.copy[language]
    readonly property var words: strings[name]
    readonly property bool hero: name==="remote" || name==="family"
    property real arrival: Math.max(0,1-Math.abs(x)/220)
    width:740; height:900
    Loader {
        active:step.hero && step.visible
        width:740; height:370
        sourceComponent:Component {
            SetupIllustration {
                remote:step.name==="remote"
                playing:step.current
                strings:step.strings
            }
        }
    }
    SymbolIcon {
        x:325; y:57; width:90; height:90
        visible:!step.hero
        symbol:Pages.symbols[step.name] || ""
        mode:"mono"; ink:"#52bdff"
        opacity:step.arrival
        scale:.72+.28*opacity
    }
    Column {
        x:52; width:636; y:step.hero ? 402 : 183; spacing:12
        UiText {
            width:parent.width; wrapMode:Text.WordWrap
            font.pixelSize:38; font.weight:Font.Bold; color:"white"
            text:step.words[0]
        }
        UiText {
            width:parent.width; wrapMode:Text.WordWrap
            color:"#efffffff"; font.pixelSize:28; font.weight:Font.Normal
            lineHeight:1.13
            text:step.words[1].replace(/Home Assistant/g,"Home\u00a0Assistant").replace(/tvOS Suite/g,"tvOS\u00a0Suite")
        }
    }
    UiText {
        visible:step.name==="pair" || step.name==="code"
        anchors.horizontalCenter:parent.horizontalCenter
        y:434; font.pixelSize:step.name==="code" ? 64 : 38
        font.weight:Font.DemiBold; color:"white"
        text:step.name==="pair" ? "tvOS-Suite.local" : "4  8  2  6  1  5"
    }
    Column {
        x:120; anchors.bottom:parent.bottom; anchors.bottomMargin:36
        Repeater {
            model:step.words.slice(2)
            SetupButton {
                label:modelData; highlighted:step.current && index===step.cursor
                turning:step.turning
            }
        }
    }
}
