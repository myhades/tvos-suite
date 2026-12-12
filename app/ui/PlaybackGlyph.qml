import QtQuick 2.9

Item {
    id: glyph
    property bool playing: false
    property color ink: 'white'
    property real cycle: 0
    property real energy: playing ? 1 : 0
    Behavior on energy { NumberAnimation { duration: 140 } }
    NumberAnimation on cycle {
        from: 0; to: 2 * Math.PI; duration: 2400
        loops: Animation.Infinite; running: glyph.visible && glyph.energy > 0
    }
    Repeater {
        model: 6
        Rectangle {
            readonly property real envelope: [0.42, 0.78, 1, 0.82, 0.93, 0.54][index]
            readonly property real level: 0.5 + 0.32 * Math.sin(glyph.cycle * (2 + index % 3) + index * 1.6)
                                          + 0.18 * Math.cos(glyph.cycle * (3 + index % 2) - index)
            width: glyph.width * 0.105
            x: index * (glyph.width-width) / 5
            anchors.verticalCenter: parent.verticalCenter
            height: glyph.height * (0.16 + 0.84 * envelope * level * glyph.energy)
            radius: width / 2; color: glyph.ink; antialiasing: true
        }
    }
}
