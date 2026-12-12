import QtQuick 2.9
import "."
Item {
    id: glyph
    property string name: ''
    property color color: 'white'
    property real symbolScale: 0.78
    readonly property string character: Style.symbol(name)
    readonly property bool pencil: name === 'pencil' || name === 'menu-pencil'

    UiText {
        anchors.centerIn: parent
        visible: glyph.character !== ''
        text: glyph.character
        color: glyph.color
        font.pixelSize: Math.round(Math.min(glyph.width, glyph.height) * glyph.symbolScale)
    }
    Loader {
        active: glyph.pencil
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.76; height: width
        sourceComponent: Canvas {
            property color ink: glyph.color
            onInkChanged: requestPaint()
            onPaint: {
                var ctx = getContext('2d');
                ctx.clearRect(0, 0, width, height);
                ctx.save();
                ctx.scale(width / 24, height / 24);
                ctx.strokeStyle = ink; ctx.lineJoin = 'round'; ctx.lineWidth = 2;
                ctx.beginPath();
                ctx.moveTo(3, 21); ctx.lineTo(4.4, 15.4); ctx.lineTo(16.6, 3.2);
                ctx.quadraticCurveTo(18, 1.8, 19.4, 3.2); ctx.lineTo(20.8, 4.6);
                ctx.quadraticCurveTo(22.2, 6, 20.8, 7.4); ctx.lineTo(8.6, 19.6);
                ctx.closePath(); ctx.moveTo(14.7, 5.1); ctx.lineTo(18.9, 9.3); ctx.stroke();
                ctx.restore();
            }
        }
    }
}
