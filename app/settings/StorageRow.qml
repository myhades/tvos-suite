import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: storage
    property var theme
    property var info
    property real outset
    property real focusFill
    readonly property color ink: theme ? theme.labelColor : 'white'

    Rectangle {
        anchors.fill: parent; radius: height / 2; antialiasing: true
        color: storage.theme.rowColor
    }
    UiText {
        x: 31; width: Math.max(0, occupied.x - x - 28)
        anchors.verticalCenter: parent.verticalCenter
        text: storage.info ? storage.info.label : ''
        elide: Text.ElideRight
        font.pixelSize: 38; font.weight: Font.Medium
        font.letterSpacing: storage.theme.labelSpacing(text)
        color: storage.ink
    }
    UiText {
        id: occupied
        anchors.right: action.left; anchors.rightMargin: 40
        anchors.verticalCenter: parent.verticalCenter
        text: storage.info ? storage.info.value : ''
        color: storage.theme.secondaryColor
        font.pixelSize: 38
    }
    Item {
        id: action
        width: 66; height: 66
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        Shadow {
            shapeW: action.width + 2 * storage.outset; shapeH: shapeW
            radius: shapeW / 2; blur: 48; dy: 14; strength: .30
            x: -storage.outset - blur; y: -storage.outset - blur + dy
            opacity: storage.focusFill; visible: opacity > 0
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: -storage.outset
            radius: height / 2; antialiasing: true
            color: Qt.tint(Qt.tint(storage.theme.rowColor, storage.theme.light ? '#60ffffff' : '#28ffffff'),
                           Qt.rgba(1,1,1,storage.focusFill))
        }
        Canvas {
            anchors.centerIn: parent
            width: 36; height: 40
            property color ink: storage.theme.light ? '#888888' : '#b5b5b5'
            onInkChanged: requestPaint()
            onPaint: {
                var ctx = getContext('2d'); ctx.clearRect(0, 0, width, height);
                ctx.save(); ctx.scale(width / 32, height / 34);
                ctx.strokeStyle = ink; ctx.lineWidth = 2.3; ctx.lineCap = 'round'; ctx.lineJoin = 'round';
                ctx.beginPath();
                ctx.moveTo(3, 8); ctx.lineTo(29, 8);
                ctx.moveTo(11, 8); ctx.lineTo(11, 3); ctx.lineTo(21, 3); ctx.lineTo(21, 8);
                ctx.moveTo(6, 8); ctx.lineTo(7.5, 29); ctx.quadraticCurveTo(8, 32, 11, 32);
                ctx.lineTo(21, 32); ctx.quadraticCurveTo(24, 32, 24.5, 29); ctx.lineTo(26, 8);
                ctx.moveTo(13, 13); ctx.lineTo(13, 26); ctx.moveTo(19, 13); ctx.lineTo(19, 26);
                ctx.stroke(); ctx.restore();
            }
        }
    }
}
