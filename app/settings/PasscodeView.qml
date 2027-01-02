import QtQuick 2.9
import "../screensaver"
import "../ui"
import "../design/materials"
import "../design/motion/Curves.js" as Motion

Item {
    id: view
    property var host
    property string mode
    property string step
    property string digits
    property string previousCode
    property string firstCode
    property int cursor: 0
    property int pressedKey: -1
    readonly property bool pressed: pressedKey!==-1 || tap.running
    // A desktop press and release may be delivered in the same frame.
    Timer { id:tap; interval:33 }
    property bool busy: false
    property bool leaving: false
    property bool accepted: false
    property string error
    property real time: 0
    property real shake: 0
    AppearanceFade { id: appearance; light: view.light; showing: view.visible }
    readonly property bool light: !!host && host.lightWall
    readonly property color ink: light ? "black" : "white"
    readonly property bool keyboardFocused: time===1 && !leaving && !notice.active
    readonly property bool inSettings: !!host && host.settingsOpenNow() && !host.tasksVisible
    readonly property real progress: Motion.progressAt(Motion.settingsDepth,time)
    signal submitted(var request)
    signal finished(bool success)

    Keys.onPressed: event.accepted=key(event.key,event.isAutoRepeat,false)
    Keys.onReleased: event.accepted=key(event.key,event.isAutoRepeat,true)
    function begin(action) {
        mode=action
        step=action==="create" ? "set" : "current"
        fade.start()
    }
    function close(success) {
        if (leaving) return
        leaving=true
        reenter.stop()
        accepted=success
        firstCode=previousCode=""
        fade.stop()
        fade.to=0
        fade.start()
    }
    function change(next) {
        error=""
        step=next
        digits=""
    }
    // Keep the fourth dot visible without swallowing the next keystroke.
    Timer { id: reenter; interval:100; onTriggered:view.change("repeat") }
    function input(number) {
        if (busy || leaving || notice.active) return
        if (reenter.running) { reenter.stop(); change("repeat") }
        error=""
        if (number<0) { digits=digits.slice(0,-1); return }
        digits+=number
        if (digits.length!==4) return
        if (step==="set") {
            firstCode=digits
            reenter.start()
        } else if (step==="repeat" && firstCode!==digits) {
            firstCode=""
            notice.alert(Ui.text("New Passcodes Don’t Match"),Ui.text("Try again. Passcodes must match exactly."))
        } else {
            busy=true
            if (step==="current") previousCode=digits
            submitted({mode:mode==="change" && step==="current" ? "verify" : mode,
                       current:previousCode,newCode:firstCode})
        }
    }
    function completed(result) {
        if (leaving) return
        busy=false
        if (result.ok) {
            if (mode==="change" && step==="current") { change("set"); return }
            if (step==="repeat") {
                accepted=true
                previousCode=firstCode=""
                notice.alert(Ui.text("Passcode Created"),Ui.text("Keep your passcode in a safe place. You’ll need it to change restrictions."))
            } else close(true)
        } else if (result.incorrect) {
            previousCode=""
            wobble.restart()
        } else {
            digits=previousCode=firstCode=""
            error=Ui.text("Try again later.")
            notice.alert(Ui.text("Restrictions"),error)
        }
    }
    function key(k,repeat,released) {
        if (leaving || busy || wobble.running || !host) return true
        if (notice.active) {
            if (!repeat && notice.shown && (released && host.isOk(k) || !released && host.isBack(k))) notice.dismiss(true)
            return true
        }
        var number=k>=Qt.Key_0 && k<=Qt.Key_9
        var erase=k===Qt.Key_Backspace && typeof previewHost !== "undefined"
        if (host.isOk(k) || number || erase) {
            if (repeat) return true
            if (!released && pressedKey===-1) {
                if (number) cursor=(k-Qt.Key_0+9)%10
                if (erase) cursor=10
                pressedKey=k
                tap.restart()
            } else if (released && pressedKey===k) {
                pressedKey=-1
                input(cursor===10 ? -1 : (cursor+1)%10)
            }
        } else if (!released && pressedKey===-1) {
            if (k===Qt.Key_Left || k===Qt.Key_Right) {
                tap.stop()
                cursor=Math.max(0,Math.min(10,cursor+(k===Qt.Key_Left ? -1 : 1)))
            } else if (!repeat && host.isBack(k)) close(false)
        }
        return true
    }
    NumberAnimation {
        id: fade; target:view; property:"time"; to:1; duration:Motion.settingsDepth.duration
        onStopped: if (view.leaving && to===0) view.finished(view.accepted)
    }
    SequentialAnimation {
        id: wobble
        // tvOS keeps all four dots until the fifth leftward pulse finishes.
        PauseAnimation { duration:15 }
        SequentialAnimation {
            loops:5
            NumberAnimation { target:view; property:"shake"; from:0; to:-18; duration:50; easing.type:Easing.InOutSine }
            NumberAnimation { target:view; property:"shake"; from:-18; to:0; duration:50; easing.type:Easing.InOutSine }
        }
        PauseAnimation { duration:15 }
        ScriptAction { script:view.digits="" }
    }
    MouseArea { anchors.fill:parent; acceptedButtons:Qt.AllButtons }
    Item {
        id: scene
        anchors.fill:parent
        Rectangle {
            anchors.fill:parent; opacity:view.progress
            visible:!view.inSettings
            color: Accessibility.opaque ? Style.opaqueBackdrop(appearance.value) : Qt.tint("#1c1c1c", Qt.rgba(186/255,185/255,187/255,appearance.value))
            SaverWallpaper {
                source:view.host ? view.host.settingsTexture : null
                base:parent.color
                visible: !Accessibility.opaque && !!source && source.hasFrame
            }
        }
        Item {
            anchors.fill:parent
            opacity:view.progress
            scale:Accessibility.reduced ? 1 : .80+.20*view.progress
            readonly property bool twoLines: view.step==="set" && view.mode==="create"
            Column {
                anchors.horizontalCenter:parent.horizontalCenter
                y: 316-height/2
                spacing:24; width:1500
                UiText {
                    width:parent.width; horizontalAlignment:Text.AlignHCenter; color:view.ink
                    font:Style.face(48+Accessibility.size,Font.Medium,.4)
                    text:Ui.text(view.step==="repeat" ? "Reenter Passcode" : view.step==="set" ?
                        (view.mode==="create" ? "Set a Passcode" : "New Passcode") :
                        view.mode==="change" ? "Current Passcode" : view.mode==="off" ? "Turn off Restrictions" : "Enter Passcode")
                }
                UiText {
                    width:parent.width; horizontalAlignment:Text.AlignHCenter; color:view.ink
                    font:Style.tvBody; wrapMode:Text.WordWrap
                    text:Ui.text(view.step==="repeat" ? "Reenter your new four-digit passcode." :
                        view.step==="set" ? (view.mode==="create" ? "To set up restrictions, enter a new four-digit passcode.\nYou will reenter the passcode whenever you change restrictions." : "Enter your new four-digit passcode.") :
                        view.mode==="off" ? "Enter your passcode to turn off restrictions." : "Enter your current four-digit passcode.")
                }
            }
            Row {
                x: (parent.width-width)/2+(Accessibility.reduced ? 0 : view.shake)
                y:parent.twoLines ? 483 : 464; spacing:20
                Repeater {
                    model:4
                    Rectangle {
                        width:100; height:180; radius:20; color:view.light ? "#32ffffff" : "#59000000"
                        Rectangle {
                            anchors.centerIn:parent; anchors.verticalCenterOffset:5
                            width:16; height:16; radius:8; color:view.ink
                            visible:index<view.digits.length
                        }
                    }
                }
            }
            Item {
                x:680; y:parent.twoLines ? 796 : 778
                opacity:notice.active ? .9 : 1
                Repeater {
                    id: keys
                    model:11
                    Item {
                        id: keycap
                        readonly property bool current:view.cursor===index && view.keyboardFocused
                        readonly property bool down:current && view.pressed
                        readonly property color ink:current ? "black" : view.ink
                        x:index*54+(index===10 ? 20 : 0)-width/2
                        y:-height/2
                        width:down ? 56 : 66
                        height:down ? 66 : 76
                        z:current ? 1 : 0
                        Loader {
                            anchors.centerIn:parent
                            opacity:keycap.current || Accessibility.contrast ? 1 : .54
                            scale:keycap.current && !keycap.down ? 1.15 : 1
                            sourceComponent:index===10 ? eraseGlyph : digitGlyph
                            Component {
                                id:digitGlyph
                                UiText {
                                    font:Style.face(48,Font.Normal)
                                    color:keycap.ink
                                    text:String((index+1)%10)
                                }
                            }
                            Component {
                                id:eraseGlyph
                                SymbolIcon { width:43; height:36; symbol:"delete.left.fill"; ink:keycap.ink }
                            }
                        }
                    }
                }
                Item {
                    anchors.fill:keys.count===11 ? keys.itemAt(view.cursor) : null
                    z:-1
                    Shadow { shapeW:parent.width; shapeH:parent.height; radius:22; dy:9; blur:38; strength:.21 }
                    Rectangle { anchors.fill:parent; radius:22; color:"#ededed" }
                    visible:focusIn.running || view.keyboardFocused
                    opacity:view.keyboardFocused ? 1 : 0
                    Behavior on opacity { NumberAnimation {id:focusIn; duration:165} }
                }
            }
        }
    }
    ConfirmDialog {
        id:notice; anchors.fill:parent; sceneSource:scene; lightAppearance:view.light
        onActiveChanged: if (!active && !view.leaving) {
            if (view.accepted || view.error) view.close(view.accepted)
            else view.change("set")
        }
    }
}
