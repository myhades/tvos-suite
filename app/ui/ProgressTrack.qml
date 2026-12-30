import QtQuick 2.9

// UIProgressView rendered at @2x, including the native shadow and 10 pt
// padding. Reveal the full track without scaling its caps or doubling alpha.
Item {
    id: track
    property bool light: false
    property real fraction: 0
    implicitWidth: 368
    implicitHeight: 10
    readonly property string prefix: "../../assets/ui/progress-" + (light ? "light-" : "dark-")
    property real split: fraction <= 0 ? 0 : fraction >= 1 ? width + 20 : 10 + Math.round(fraction * width)
    Behavior on split { enabled: track.visible; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Item {
        x: -10; y: -10; height: parent.height + 20; width: track.split; clip: true
        Image { width: track.width + 20; height: parent.height; source: track.prefix + "full.png" }
    }
    Item {
        x: track.split - 10; y: -10; height: parent.height + 20; width: track.width + 20 - track.split; clip: true
        Image { x: -track.split; width: track.width + 20; height: parent.height; source: track.prefix + "empty.png" }
    }
}
