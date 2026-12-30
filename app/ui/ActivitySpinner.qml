import QtQuick 2.9

Item {
    id: wheel
    property color ink: "white"
    property real phase: 0
    NumberAnimation on phase {
        running: wheel.visible && wheel.opacity > 0
        from: 0; to: 8; duration: 800
        loops: Animation.Infinite
        easing.type: Easing.Linear
    }
    Repeater {
        model: 8
        Item {
            anchors.fill: parent
            rotation: index * 45
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: wheel.width * 5 / 36; height: wheel.height / 3; radius: width / 2
                antialiasing: true; color: wheel.ink
                // Keep the spokes fixed and move the highlight continuously.
                opacity: {
                    var d = (wheel.phase - index + 8) % 8;
                    var t = d > 7 ? 8 - d : Math.min(1, d / 4.2);
                    return .60 - .41 * t * t * (3 - 2 * t);
                }
            }
        }
    }
}
