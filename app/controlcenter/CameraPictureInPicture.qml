import QtQuick 2.9
import "../ui"
import "CameraMotion.js" as Motion

Item {
    id: pip
    property bool controlsVisible: false
    property bool pointerEnabled: false
    property int corner: 0
    property int selected: 1
    property bool confirmHeld: false
    property string cameraName
    property string cameraSymbol
    property Item videoFeed
    property url imageSource
    readonly property rect target: parent ? Motion.pinRect(parent.width, parent.height, corner) : Qt.rect(0,0,0,0)
    readonly property rect currentRect: Qt.rect(x,y,width,height)
    readonly property var actions: [
        {name:"Return to Full Screen", symbol:"pip.exit"},
        {name:"Close Picture in Picture", caption:"Close", symbol:"xmark"},
        {name:"Move to Next Corner", corner:(corner + 1) % 4}
    ]
    signal closeRequested()
    signal expandRequested()
    signal controlsRequested()
    signal dismissControlsRequested()
    signal cornerRequested(int nextCorner)

    x:target.x; y:target.y; width:target.width; height:target.height
    Behavior on x { enabled:pip.visible && pip.controlsVisible; NumberAnimation { duration:320; easing.type:Easing.OutCubic } }
    Behavior on y { enabled:pip.visible && pip.controlsVisible; NumberAnimation { duration:320; easing.type:Easing.OutCubic } }
    onControlsVisibleChanged: {
        confirmHeld=false;
        if (controlsVisible) selected=1;
    }

    function activate(index) {
        if (index===0) expandRequested();
        else if (index===1) closeRequested();
        else if (index===2) cornerRequested((corner+1)%4);
    }

    function key(key, back, okay, repeat, released) {
        if (released) {
            if (okay && confirmHeld && !repeat) {
                confirmHeld=false;
                activate(selected);
            }
        } else if (okay && !repeat) confirmHeld=true;
        else if (back && !repeat) dismissControlsRequested();
        else if (key===Qt.Key_Left) selected=Math.max(0,selected-1);
        else if (key===Qt.Key_Right) selected=Math.min(actions.length-1,selected+1);
    }

    CameraFrame {
        id: frame
        anchors.fill: parent
        corner:22; matte:"black"; bottomBadges:true; nameVisible:false
        badgeOpacity: pip.controlsVisible ? 0 : 1
        cameraName:pip.cameraName; cameraSymbol:pip.cameraSymbol; videoFeed:pip.videoFeed; imageSource:pip.imageSource
    }
    MouseArea { anchors.fill:parent; enabled:pip.pointerEnabled && !pip.controlsVisible; onClicked:pip.controlsRequested() }
    Item {
        anchors.fill:parent
        opacity:pip.controlsVisible ? 1 : 0
        visible:opacity>0
        Behavior on opacity { NumberAnimation { duration:140 } }
        CameraButtons {
            id: buttons
            anchors.horizontalCenter:parent.horizontalCenter
            anchors.bottom:parent.bottom; anchors.bottomMargin:51
            spacing:22; diameter:64
            picture:frame.picture; pictureReady:frame.streaming || frame.hasStill
            actions:pip.actions; selectedIndex:pip.selected
            interactive:pip.controlsVisible && pip.pointerEnabled
            pointerEnabled:interactive
            onHovered: function(index) { pip.selected=index; }
            onActivated: function(index) { pip.activate(index); }
        }
        UiText {
            anchors.top:buttons.bottom; anchors.topMargin:10; anchors.horizontalCenter:buttons.horizontalCenter
            text:Ui.text(pip.actions[pip.selected].caption || pip.actions[pip.selected].name)
            font.pixelSize:20; color:"white"
            style:Text.Raised; styleColor:"#99000000"
        }
    }
}
