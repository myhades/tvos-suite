import QtQuick 2.9
import "controls"
import "../ui"
import "SetupPages.js" as Pages

Item {
    id: step
    signal tutorialUnavailable()
    property string backupPath
    property string name
    property Item surface
    property var strings
    property int cursor
    property bool current
    property bool turning
    property bool pressed
    property real pageTime
    property bool waiting
    property bool suspended
    property int lesson
    property int tutorialDirection
    property var backups
    property var settings
    property string address
    property string code
    property real iconTime
    readonly property var words: strings[name]
    readonly property bool remote: name==="remote"
    readonly property int familyHeight:360
    readonly property bool family: name==="family"
    readonly property bool restore: name==="backup"
    readonly property bool pairing: name==="pair" || name==="code"
    width:740; height:900
    Loader {
        id:illustration
        active:step.remote || step.family
        anchors.fill:parent
        onStatusChanged: if (status===Loader.Error && step.remote) Qt.callLater(step.tutorialUnavailable)
        Component.onCompleted: if (active) setSource("SetupIllustration.qml", {
            surface:Qt.binding(function(){return step.surface;}),
            remote:step.remote,
            familyHeight:step.familyHeight,
            pageTime:Qt.binding(function(){return step.pageTime;}),
            panelOffset:Qt.binding(function(){return step.parent.x;}),
            lesson:Qt.binding(function(){return step.lesson;}),
            tutorialDirection:Qt.binding(function(){return step.tutorialDirection;}),
            strings:Qt.binding(function(){return step.strings;}),
            pressed:Qt.binding(function(){return step.pressed;}),
            active:Qt.binding(function(){return step.current;})
        })
    }
    SetupSymbol {
        x:325; y:57; width:90; height:90
        visible:!step.remote && !step.family
        symbol:Pages.symbols[step.name] || ""
        elapsed:step.iconTime
        departure:step.current ? 1 : Math.max(0,1-Math.abs(parent.x)/340)
    }
    Column {
        id:caption
        opacity:step.remote && illustration.item ? 1-illustration.item.hideHeading : 1
        x:50; width:640; y:step.remote ? 60 : step.family ? step.familyHeight+30 : 184; spacing:10
        Item {
            width:parent.width; height:title.implicitHeight
            UiText {
                id:title
                width:spinner.visible ? Math.min(implicitWidth,parent.width-spinner.width-14) : parent.width; wrapMode:Text.WordWrap
                font:Style.setupTitle; color:Style.setupHeading
                text:step.words[0]
            }
            ActivitySpinner {
                id:spinner
                visible:step.restore || step.pairing || step.name==="catalog"
                width:31; height:31; anchors.left:title.right; anchors.leftMargin:14; anchors.verticalCenter:parent.verticalCenter
            }
        }
        SetupBody {
            surface:step.surface
            panelPosition:Qt.point(caption.x,caption.y+y)
            width:parent.width
            text:step.words[1].replace(/Home Assistant/g,"Home\u00a0Assistant").replace(/tvOS Suite/g,"tvOS\u00a0Suite")
        }
        SetupBody {
            visible:step.restore
            surface:step.surface
            panelPosition:Qt.point(caption.x,caption.y+y)
            width:parent.width; wrapMode:Text.Wrap
            text:visible ? step.backupPath : ""
        }
    }
    Column {
        id:pairDetails
        visible:step.pairing
        anchors.horizontalCenter:parent.horizontalCenter
        y:Math.max(434,caption.y+caption.height+26); spacing:12
        UiText {
            width:612; wrapMode:Text.Wrap; horizontalAlignment:Text.AlignHCenter
            font:Style.face(step.name==="code" ? 64 : 38, Font.DemiBold); color:"white"
            text:step.name==="code" ? step.code.split("").join("  ") : step.address
        }
        SetupBody {
            surface:step.surface
            panelPosition:Qt.point(pairDetails.x,pairDetails.y+y)
            visible:step.name==="pair" && !!step.settings && !step.settings.listening
            width:612; wrapMode:Text.WordWrap; horizontalAlignment:Text.AlignHCenter
            text:step.strings.offline
        }
    }
    Loader {
        active:step.restore
        x:64; width:612; y:caption.y+caption.height+16; height:900-y
        sourceComponent:Item {
            clip:true
            ListView {
                anchors.fill:parent
                topMargin:20; bottomMargin:32; spacing:0
                model:step.backups
                currentIndex:step.cursor
                highlightMoveDuration:180; highlightMoveVelocity:-1
                preferredHighlightBegin:20; preferredHighlightEnd:height-32
                highlightRangeMode:ListView.ApplyRange
                interactive:false
                delegate:SetupButton {
                    width:500; x:56
                    surface:step.surface
                    label:modelData.replace(/\.tvossuite$/i,"")
                    suspended:step.suspended
                    highlighted:step.current && index===step.cursor
                    pressed:highlighted && step.pressed
                    turning:step.turning
                    readonly property real rowTop:y-ListView.view.contentY
                    opacity:Math.min(1,Math.max(0,(rowTop+height)/56),Math.max(0,(ListView.view.height-rowTop)/56))
                }
            }
        }
    }
    Column {
        x:120; anchors.bottom:parent.bottom; anchors.bottomMargin:42
        opacity:step.remote && illustration.item ? 1-illustration.item.hideButtons : 1
        Repeater {
            model:step.words.slice(2)
            SetupButton {
                surface:step.surface
                suspended:step.suspended
                waiting:step.waiting
                busy:waiting && index===0
                z:highlighted ? -1 : 0
                label:modelData; highlighted:step.current && !waiting && index===step.cursor
                pressed:highlighted && step.pressed
                turning:step.turning
            }
        }
    }
}
