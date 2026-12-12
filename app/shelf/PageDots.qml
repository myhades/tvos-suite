import QtQuick 2.9

Row {
    id: dots
    property int count: 0
    property int current: -1
    property real dotSize: 9
    property real idleOpacity: 0.25
    readonly property int visibleDots: Math.min(count, 8)
    property int firstDot: 0
    spacing: 12

    function followPage() {
        firstDot = Math.min(Math.max(0, count - visibleDots),
            Math.max(0, Math.min(current - 2, Math.max(firstDot, current - visibleDots + 3))));
    }
    onCurrentChanged: followPage()
    onVisibleDotsChanged: followPage()
    onCountChanged: followPage()

    Repeater {
        model: dots.visibleDots
        Rectangle {
            id: dot
            width: dots.dotSize; height: width; radius: width / 2; color: "white"
            readonly property int edge: Math.min(dots.firstDot > 0 ? index : 2,
                dots.firstDot + dots.visibleDots < dots.count ? dots.visibleDots - 1 - index : 2)
            scale: edge === 0 ? 4/9 : edge === 1 ? 7/9 : 1
            opacity: dots.idleOpacity
            states: State {
                name: "lit"; when: index + dots.firstDot === dots.current
                PropertyChanges { target: dot; opacity: 1 }
            }
            transitions: Transition {
                from: "lit"; to: ""
                NumberAnimation { property: "opacity"; duration: 250; easing.type: Easing.OutSine }
            }
        }
    }
}
