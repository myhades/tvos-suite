import QtQuick 2.9
import "../controlcenter"
import "../design/motion"
import "../ui"
import "../design/materials/MaterialStyles.js" as Styles
import "CameraMotion.js" as Motion

BlurDismiss {
    id: pip
    property bool pinned: false
    property bool closingWithControls: false
    signal closed()
    function close() {
        if (closing) return;
        closingWithControls=controlsVisible;
        dismiss();
    }
    onDismissed: if (pinned) closed()
    property string buttonHint: "LG Magic Remote"
    property bool controlsVisible: false
    property bool pointerEnabled: false
    property int corner: 0
    property int selected: 1
    readonly property real buttonFocusX: parent && parent.width > 0 ?
        (x + width / 2 + (selected - 1) * (buttons.diameter + buttons.spacing)) / parent.width : .5
    property bool confirmHeld: false
    property string cameraName
    property string cameraSymbol
    property Item videoFeed
    property url imageSource
    readonly property rect target: parent ? Motion.pinRect(parent.width, parent.height, corner) : Qt.rect(0,0,0,0)
    readonly property rect currentRect: Qt.rect(x,y,width,height)
    readonly property var actions: [
        {name:"Return to Full Screen", caption:"Full Screen", symbol:"pip.exit"},
        {name:"Close Picture in Picture", caption:"Close", symbol:"xmark"},
        {name:"Move to Next Corner", caption:"Move", corner:(corner + 1) % 4}
    ]
    signal closeRequested()
    signal expandRequested()
    signal controlsRequested()
    signal dismissControlsRequested()
    signal cornerRequested(int nextCorner)

    x:target.x; y:target.y; width:target.width; height:target.height
    Behavior on x { enabled:pip.visible && pip.controlsVisible; NumberAnimation { duration:Motion.cornerMove.duration; easing.type:Easing.Bezier; easing.bezierCurve:Motion.cornerMove.curve } }
    Behavior on y { enabled:pip.visible && pip.controlsVisible; NumberAnimation { duration:Motion.cornerMove.duration; easing.type:Easing.Bezier; easing.bezierCurve:Motion.cornerMove.curve } }
    property bool hintPending: false
    onPinnedChanged: {
        if (!pinned) resetDismissal();
        hintPending=pinned;
    }
    Timer {
        id: hintTimer
        interval: 4500
        running: pip.visible && pip.hintPending && !pip.controlsVisible
        onTriggered: pip.hintPending=false
    }
    onControlsVisibleChanged: {
        confirmHeld=false;
        if (controlsVisible) { selected=1; hintPending=false; }
    }

    function activate(index) {
        if (index===0) expandRequested();
        else if (index===1) closeRequested();
        else if (index===2) cornerRequested((corner+1)%4);
    }

    function key(key, back, okay, repeat, released) {
        if (closing) return;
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

    content: Item {
        parent: pip
        anchors.fill: parent
        CameraFrame {
            id: frame
            anchors.fill: parent
            corner:22; matte:"black"; bottomBadges:true; nameVisible:false
            badgeOpacity: 1-Math.max(hint.opacity,controls.opacity)
            cameraName:pip.cameraName; cameraSymbol:pip.cameraSymbol; videoFeed:pip.videoFeed; imageSource:pip.imageSource
        }
        MouseArea { anchors.fill:parent; enabled:pip.pointerEnabled && !pip.controlsVisible; onClicked:pip.controlsRequested() }
        Item {
            id: hint
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 15
            height: 54; width: copy.width+46
            visible: opacity>0
            opacity: pip.visible && pip.hintPending && !pip.controlsVisible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 205; easing.type: Easing.InOutSine } }
            CameraBackdrop {
                id: hintBackdrop
                picture: frame.picture; pictureReady: frame.streaming || frame.hasStill
                sampleRect: Qt.rect(hint.x-20,hint.y-20,hint.width+40,hint.height+40)
                spread: Styles.pictureControls.blurSpread
            }
            CenterSurface {
                anchors.fill: parent
                pictureControl: true; sampled: false; blurProgress: 1
                start: Qt.point(hint.x,hint.y); end: Qt.point(hint.x+width,hint.y+height)
                sharp: hintBackdrop.sharp; soft: hintBackdrop.soft
                sampleRect: hintBackdrop.sampleRect; sampleMix: hintBackdrop.pictureReady ? 1 : 0
            }
            Row {
                id: copy
                anchors.centerIn: parent; spacing: Style.inlineKeySpacing
                readonly property var parts: Ui.text("Press %1 for Options", "\ufffc").split("\ufffc")
                UiText { text:copy.parts[0].trim(); font:Style.pipInstruction; color:"white" }
                RemoteKeyHint { width:23; preference:pip.buttonHint }
                UiText { text:(copy.parts[1] || "").trim(); font:Style.pipInstruction; color:"white" }
            }
        }
        Item {
            id: controls
            anchors.fill:parent
            visible:opacity>0
            opacity: pip.controlsVisible || (pip.closing && pip.closingWithControls) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: pip.controlsVisible ? 105 : 155; easing.type:Easing.OutSine } }
            property real reveal: pip.controlsVisible || (pip.closing && pip.closingWithControls) ? 1 : 0
            Behavior on reveal {
                NumberAnimation {
                    duration: pip.controlsVisible ? 330 : 175
                    easing.type: Easing.Bezier
                    easing.bezierCurve: pip.controlsVisible ? [.14,.58,.21,1,1,1] : [.4,0,.8,.55,1,1]
                }
            }
            CameraButtons {
                id: buttons
                anchors.horizontalCenter:parent.horizontalCenter
                anchors.bottom:parent.bottom; anchors.bottomMargin:48
                compact:true; spacing:22; diameter:68
                reveal:.36+.64*controls.reveal
                picture:frame.picture; pictureReady:frame.streaming || frame.hasStill
                actions:pip.actions; selectedIndex:pip.selected
                interactive:pip.controlsVisible && pip.pointerEnabled
                pointerEnabled:interactive
                onHovered: function(index) { pip.selected=index; }
                onActivated: function(index) { pip.activate(index); }
            }
            UiText {
                anchors.top:buttons.bottom; anchors.topMargin:12
                anchors.horizontalCenter:buttons.horizontalCenter
                anchors.horizontalCenterOffset:(pip.selected-1)*(buttons.diameter+buttons.spacing)
                text:Ui.text(pip.actions[pip.selected].caption || pip.actions[pip.selected].name)
                font:Style.face(21, Font.Medium, .35); color:"white"
            }
        }
    }
}
