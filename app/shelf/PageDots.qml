import QtQuick 2.9

import "../design/motion/Curves.js" as Curves

Item {
    id: dots
    property int count: 0
    property int current: -1
    property real dotSize: 9
    property real idleOpacity: 0.25
    property real spacing: 12
    readonly property real pitch: dotSize + spacing
    readonly property int visibleDots: Math.min(count, 8)
    property int firstDot: 0
    property int previousPage: -1
    property int previousStart: 0
    property int nextStart: 0
    property bool sliding: false
    implicitWidth: Math.max(0, visibleDots * pitch - spacing)
    implicitHeight: dotSize

    // tvOS 27.2 UIPageControl, 8 visible slots. Times start at the last stationary frame.
    readonly property var travel: Curves.fromPoints([[0,0],[17,.143],[33,.286],[50,.476],
        [67,.667],[83,.762],[100,.857],[117,.905],[134,.952],[167,1]])
    readonly property var resize: Curves.fromPoints([[0,0],[17,.12],[33,.275],[50,.476],
        [67,.64],[83,.77],[100,.86],[117,.92],[133,.95],[167,.985],[250,1]])
    readonly property var enter: Curves.fromPoints([[0,0],[17,.03],[33,.065],[50,.397],
        [67,.652],[83,.792],[100,.878],[133,.96],[167,.99],[250,1]])
    readonly property var lastEnter: Curves.fromPoints([[0,0],[17,.015],[33,.413],[50,.613],
        [67,.754],[83,.848],[100,.909],[133,.969],[167,.99],[250,1]])
    readonly property var openEdge: Curves.fromPoints([[0,0],[17,.686],[33,.839],[50,.997],[67,1],[250,1]])
    readonly property var leave: Curves.fromPoints([[0,0],[17,.09],[33,.218],[50,.378],
        [67,.545],[83,.714],[100,.98],[134,.985],[167,.995],[250,1]])
    property real windowPosition: firstDot
    Behavior on windowPosition {
        enabled: dots.sliding
        NumberAnimation { duration: dots.travel.duration; easing.bezierCurve: dots.travel.curve }
    }

    function followPage(reset) {
        var slots = Math.min(count, 8);
        sliding = !reset && previousPage >= 0 && current >= 0 && Math.abs(current - previousPage) === 1;
        previousStart = firstDot;
        var start = sliding ? firstDot : 0;
        nextStart = Math.min(Math.max(0, count - slots),
            Math.max(0, Math.min(current - 2, Math.max(start, current - slots + 3))));
        firstDot = nextStart;
        previousPage = current;
    }
    onCurrentChanged: followPage(false)
    onCountChanged: followPage(true)

    Repeater {
        model: dots.count
        Rectangle {
            id: dot
            x: (index - dots.windowPosition) * dots.pitch
            width: dots.dotSize; height: width; radius: width / 2; color: "white"
            readonly property int slot: index - dots.firstDot
            readonly property int edge: Math.min(dots.firstDot > 0 ? slot : 2,
                dots.firstDot + dots.visibleDots < dots.count ? dots.visibleDots - 1 - slot : 2)
            scale: edge < 0 ? 0 : edge === 0 ? .446 : edge === 1 ? .759 : 1
            readonly property int oldSlot: index - dots.previousStart
            readonly property bool entering: oldSlot < 0 || oldSlot >= dots.visibleDots
            readonly property bool openingEdge: (dots.nextStart === 0 && oldSlot === 0) ||
                (dots.nextStart + dots.visibleDots === dots.count && oldSlot === dots.visibleDots - 1)
            readonly property bool leaving: index < dots.nextStart || index >= dots.nextStart + dots.visibleDots
            visible: scale > .001
            Behavior on scale {
                enabled: dots.sliding
                NumberAnimation {
                    duration: dots.resize.duration
                    easing.bezierCurve: dot.leaving ? dots.leave.curve : dot.openingEdge ? dots.openEdge.curve : dot.entering ?
                        (index === 0 || index === dots.count - 1 ? dots.lastEnter.curve : dots.enter.curve) :
                        dots.resize.curve
                }
            }
            opacity: dots.idleOpacity
            states: State {
                name: "lit"; when: index === dots.current
                PropertyChanges { target: dot; opacity: 1 }
            }
            transitions: Transition {
                from: "lit"; to: ""
                NumberAnimation { property: "opacity"; duration: 250; easing.type: Easing.OutSine }
            }
        }
    }
}
