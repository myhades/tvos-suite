import QtQuick 2.9
Item {
    id: pager
    anchors.fill: parent
    property bool onScreen: false
    property int count: 0
    property var background
    // Follow the image behind the dots as the dividing edge crosses the center.
    readonly property var centerScene: background && (background.pageDirection && background.pageProgress < 0.5
        ? background.back.scene : background.front.scene)
    readonly property int centerIndex: centerScene && centerScene.pageIndex !== undefined ? centerScene.pageIndex : -1
    property int current: -1
    onCenterIndexChanged: {
        if (background && background.pageDirection && onScreen) handoff.restart();
        else { handoff.stop(); current = centerIndex; }
    }
    Timer {
        id: handoff
        // The new dot appears one or two rendered frames after the edge passes it.
        interval: 25
        onTriggered: pager.current = pager.centerIndex
    }
    signal navigate(int step)
    enabled: onScreen && count > 1
    visible: enabled || capsule.opacity > 0

    Repeater {
        model: [-1, 1]
        PagerGlass {
            id: arrow
            backdrop: pager.background
            readonly property bool available: pager.current >= 0 && (modelData < 0 ? pager.current > 0 : pager.current < pager.count - 1)
            opacity: arrowFade.value
            enabled: pager.enabled && available
            visible: opacity > 0
            FilmControlFade { id: arrowFade; active: pager.enabled && arrow.available }
            width: 80; height: 80
            x: modelData < 0 ? 90 : pager.width - 90 - width
            anchors.verticalCenter: parent.verticalCenter
            Canvas {
                anchors.centerIn: parent; width: 28; height: 38
                anchors.horizontalCenterOffset: 2 * modelData
                anchors.verticalCenterOffset: 1
                rotation: modelData < 0 ? 180 : 0
                onPaint: {
                    var c = getContext('2d'); c.clearRect(0,0,width,height);
                    c.beginPath(); c.moveTo(8,7); c.lineTo(20,19); c.lineTo(8,31);
                    c.lineWidth = 3.5; c.lineJoin = c.lineCap = 'round'; c.strokeStyle = 'white'; c.stroke();
                }
            }
            MouseArea { anchors.fill: parent; onClicked: pager.navigate(modelData) }
        }
    }
    PagerGlass {
        id: capsule
        pageIndicator: true
        opacity: dotsFade.value
        visible: opacity > 0
        FilmControlFade { id: dotsFade; active: pager.enabled }
        backdrop: pager.background
        width: dots.width + 32; height: 36
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 20
        PageDots { id: dots; anchors.centerIn: parent; count: pager.count; current: pager.current }
    }
}
