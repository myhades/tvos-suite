import QtQuick 2.9
import "../controlcenter"
import "../design/focus"
import "../design/materials"
import "../design/motion"
import "../design/motion/Curves.js" as Curves
import "CameraMotion.js" as Motion
import "../ui"

Item {
    id: strip
    property Item cameraView
    property Item picture
    property bool pictureReady
    readonly property Item controller: cameraView.center
    readonly property bool opened: cameraView.mode==="accessories"
    readonly property var devices: controller.cameraAccessories
    property int selected: 0
    property real reveal: 0
    // The full-screen controls return after the cards have cleared the bottom.
    // Evaluate all three tracks from one clock, including interrupted flights.
    property real identityOpacity: 1
    property real buttonsOpacity: 1
    visible: reveal>0 || (opened && flight.running)
    enabled: opened
    onOpenedChanged: {
        flight.origin=reveal;
        flight.identityStart=identityOpacity;
        flight.buttonsStart=buttonsOpacity;
        flight.entering=opened;
        flight.path=opened ? Motion.accessoriesUp : Motion.accessoriesDown;
        flight.play(Math.max(flight.path.duration,465));
    }
    MotionClock {
        id: flight
        property real origin: 0
        property bool entering: false
        property real identityStart: 1
        property real buttonsStart: 1
        function fade(start, delay, ms) {
            var t=Math.max(0,Math.min(1,(elapsed-(entering ? 0 : delay))/ms));
            return Motion.mix(start,entering ? 0 : 1,t);
        }
        property var path: Motion.accessoriesUp
        onElapsedChanged: {
            strip.reveal=Motion.mix(origin,entering ? 1 : 0,Curves.progressAt(path,elapsed/path.duration));
            strip.identityOpacity=fade(identityStart,130,145);
            strip.buttonsOpacity=fade(buttonsStart,400,65);
        }
        onFinished: strip.reveal=strip.opened ? 1 : 0
    }
    function reset() { selected=0; }
    function move(delta) {
        var next=selected+delta;
        if (next<0 || next>=devices.length || next===selected) return;
        selected=next;
        if (cameraView.host) cameraView.host.cameraFocusSound((194+228*selected-row.offset)/width);
    }
    function activate() {
        var device=devices[selected];
        if (device && typeof device.on==="boolean") controller.accessoryRequested(device.id);
    }
    onDevicesChanged: selected=Math.max(0,Math.min(selected,devices.length-1))

    // One cropped live texture for the whole row, including during lateral motion.
    CameraBackdrop {
        id: backdrop
        picture: strip.picture
        pictureReady: strip.pictureReady
        sampleRect: Qt.rect(0,strip.height-320,strip.width,320)
    }
    Item {
        id: row
        property real offset: Math.max(0,strip.selected-7)*228 + (strip.selected>=7 ? 64 : 0)
        Behavior on offset { enabled: strip.visible; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        x: 90-offset
        y: strip.height+12-280*strip.reveal
        Repeater {
            model: strip.visible ? strip.devices.length : 0
            delegate: Item {
                id: tile
                readonly property var device: strip.devices[index] || ({})
                readonly property bool available: typeof device.on==="boolean"
                readonly property bool powered: device.on===true
                readonly property bool highlighted: index===strip.selected
                readonly property color accent: device.type==="light" || device.type==="switch" || device.type==="outlet" ?
                    "#ffda27" : Qt.darker(device.fill || "#dcf2fa",1.24)
                x: index*228
                width: 208; height: width
                scale: lift.zoom
                visible: x+row.x > -250 && x+row.x < strip.width+40
                z: highlighted ? 1 : 0
                PosterFocusMotion {
                    id: lift
                    focused: tile.highlighted
                    zoomGain: .07
                    pressed: tap.pressed
                    Component.onCompleted: { stop(); amount=focused ? 1 : 0; }
                }
                Shadow {
                    shapeW: tile.width; shapeH: tile.height; radius: 54
                    blur: 45; strength: .36; dy: 14; opacity: lift.amount
                }
                CenterSurface {
                    anchors.fill: parent
                    radius: 54; continuous: true
                    start: { row.x; row.y; tile.x; tile.scale; return mapToItem(strip,0,0); }
                    end: { row.x; row.y; tile.x; tile.scale; return mapToItem(strip,width,height); }
                    sharp: backdrop.sharp; soft: backdrop.soft
                    sampleRect: backdrop.sampleRect
                    sampleMix: strip.pictureReady ? 1 : 0
                    sampled: false; blurProgress: 1
                    rimVisibility: .80*(1-lift.amount)
                    focusAmount: lift.amount
                }
                Rectangle {
                    x: 24; y: 24; width: 48; height: 48; radius: 24
                    color: tile.powered ? tile.accent : tile.highlighted ? "#24000000" : "#26ffffff"
                    Behavior on color { ColorAnimation { duration: 145 } }
                    SymbolIcon {
                        anchors.centerIn: parent
                        width: 26; height: 26
                        symbol: tile.powered && tile.device.hasNativeStates ? tile.device.symbol+"-on-white" : tile.device.symbol || ""
                        ink: tile.powered ? "white" : tile.accent
                    }
                }
                Column {
                    x: 24; y: 107
                    Repeater {
                        model: 3
                        delegate: UiText {
                            width: 166; height: 27
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 20
                            font.weight: index===1 ? Font.DemiBold : Font.Medium
                            color: tile.highlighted ? "#171719" : "white"
                            Behavior on color { ColorAnimation { duration: 135 } }
                            opacity: index===1 ? 1 : .78
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            text: index===0 ? strip.controller.cameraRoom || Ui.text("Unnamed Room") :
                                  index===1 ? tile.device.title || "" :
                                  Ui.text(!tile.available ? "No Response" : tile.powered ? "On" : "Off")
                        }
                    }
                }
                Accessible.role: Accessible.Button
                Accessible.name: device.title || ""
                MouseArea {
                    id: tap
                    anchors.fill: parent
                    hoverEnabled: strip.controller.pointerEnabled
                    onPositionChanged: strip.move(index-strip.selected)
                    onClicked: { strip.selected=index; strip.activate(); }
                }
            }
        }
    }
}
