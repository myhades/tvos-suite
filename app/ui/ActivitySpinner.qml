import QtQuick 2.9

Item {
    id: wheel
    property color ink: "white"
    property int phase: 0
    Timer { interval: 100; running: wheel.visible; repeat: true; onTriggered: wheel.phase = (wheel.phase + 1) % 8 }
    Repeater {
        model: 8
        Item {
            anchors.fill: parent
            rotation: index * 45
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: wheel.width * 5 / 36; height: wheel.height / 3; radius: width / 2
                antialiasing: true; color: wheel.ink
                opacity: Math.max(.19, .60 - .10 * ((wheel.phase - index + 8) % 8))
            }
        }
    }
}
