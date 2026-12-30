import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: button
    property Item center
    property bool selected
    property real radius: Math.min(height/2, 62)
    property bool fixedFocus: false
    property real flightShadow: 0
    property real restingFocus: 1.05
    property bool pressed
    readonly property string pose: pressed ? 'pressed' : selected ? 'focused' : 'rest'
    property string previousPose: 'rest'
    scale: 1
    z: selected ? 2 : focusShadow.opacity > 0 ? 1 : 0
    property bool ready: false
    Component.onCompleted: {
        if (!fixedFocus) scale=selected ? restingFocus : 1;
        previousPose=pose;
        ready=true;
    }
    onPoseChanged: {
        var wasPressed=previousPose==='pressed';
        previousPose=pose;
        if (!ready) return;
        settle.stop(); pulse.stop(); compression.stop();
        if (fixedFocus) return;
        if (Accessibility.reduced || center.morphing) { scale=selected ? restingFocus : 1; return; }
        if (pressed || (wasPressed && selected)) compression.start();
        else if (selected) pulse.start();
        else settle.start();
    }
    SequentialAnimation {
        id: pulse
        NumberAnimation { target:button; property:'scale'; to:button.restingFocus+0.052; duration:100; easing.type:Easing.OutCubic }
        NumberAnimation { target:button; property:'scale'; to:button.restingFocus; duration:180; easing.type:Easing.InOutSine }
    }
    NumberAnimation { id:settle; target:button; property:'scale'; to:1; duration:150; easing.type:Easing.OutCubic }
    NumberAnimation {
        id:compression; target:button; property:'scale'
        to:button.pressed ? Math.max(1,button.restingFocus-.038) : button.restingFocus
        duration:button.pressed ? 105 : 145; easing.type:Easing.OutCubic
    }
    property real emphasis: selected ? 1 : 0
    Behavior on emphasis { NumberAnimation { duration: 85 } }
    Shadow {
        id: focusShadow
        visible: opacity > 0
        opacity: button.fixedFocus ? button.flightShadow :
                 button.selected && !button.pressed && !button.center.restoringSourceShadow ? 1 : 0
        Behavior on opacity { enabled: !button.fixedFocus; NumberAnimation { duration: button.pressed ? 95 : 175; easing.type: Easing.InOutSine } }
        shapeW: button.width; shapeH: button.height
        radius: button.radius; blur: 62; dy: 22.5; strength: .31
    }
}
