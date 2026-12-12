import QtQuick 2.9
import "../design/materials"
import "../design/focus"
import "../ui"
import "../shelf"
import "../home" as Home

Item {
    id: card
    width: 410; height: 231
    property var theme
    property url thumbnail
    property string caption
    property bool focused: false
    property bool pressed: false
    property bool omitted: false
    property bool downloading: false
    readonly property real focusLight: Math.max(0, Math.min(1,motion.amount))
    PosterFocusMotion {
        id: motion
        focused: card.focused
        pressed: card.pressed
        posterHeight: card.height
        focusLift: 0
        zoomGain: 40 / 410
        useTileCurve: true
    }
    Item {
        anchors.fill: parent
        scale: motion.zoom
        ShaderEffectSource {
            id: haloSource
            sourceItem: halo.opacity > 0 && art.status === Image.Ready ? art : null
            textureSize: Qt.size(4,4); smooth: true; visible: false
        }
        Glow {
            id: halo
            shapeW: card.width; shapeH: card.height; radius: 21
            source: haloSource; strength: .28
            opacity: card.focusLight
            visible: opacity > 0 && art.status === Image.Ready
        }
        Shadow {
            shapeW: card.width; shapeH: card.height; radius: 21
            blur: 21 + 45 * card.focusLight
            dy: 7 + 15 * card.focusLight
            strength: .16 + .16 * card.focusLight
        }
        Rectangle {
            anchors.fill: parent; radius: 21
            visible: art.status !== Image.Ready
            antialiasing: true
            color: card.theme.light ? '#d1d0d5' : card.theme.rowColor
            Row {
                anchors.centerIn: parent; spacing: 20
                Repeater {
                    model: 3
                    Rectangle { width: 20; height: 20; radius: 10; color: card.theme.secondaryColor }
                }
            }
            Home.TileLight { anchors.fill: parent; radius: 21; lit: card.focusLight }
        }
        RoundedImage {
            id: art
            anchors.fill: parent; radius: 21
            source: card.thumbnail
            visible: status === Image.Ready
            lit: card.focusLight
        }
        Rectangle {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: 12; width: 48; height: 48; radius: 24
            color: '#a6000000'; antialiasing: true
            visible: card.downloading
            ActivitySpinner { anchors.centerIn: parent; width: 27; height: 27 }
        }
        Canvas {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.rightMargin: 16; anchors.bottomMargin: 21
            width: 51; height: 35
            visible: card.omitted
            onPaint: {
                var ctx = getContext('2d');
                ctx.clearRect(0, 0, width, height);
                ctx.fillStyle = 'white'; ctx.strokeStyle = 'white'; ctx.lineCap = 'round';
                ctx.beginPath();
                ctx.moveTo(1, 17.5); ctx.bezierCurveTo(12, -3, 39, -3, 50, 17.5);
                ctx.bezierCurveTo(39, 38, 12, 38, 1, 17.5);
                ctx.closePath(); ctx.fill();
                ctx.globalCompositeOperation = 'destination-out';
                ctx.beginPath(); ctx.arc(25.5, 17.5, 9.5, 0, 2 * Math.PI); ctx.fill();
                ctx.beginPath(); ctx.moveTo(9, 2); ctx.lineTo(41, 33);
                ctx.lineWidth = 7; ctx.stroke();
                ctx.globalCompositeOperation = 'source-over';
                ctx.beginPath(); ctx.arc(25.5, 17.5, 5.4, 0, 2 * Math.PI); ctx.fill();
                ctx.globalCompositeOperation = 'destination-out'; ctx.lineWidth = 7;
                ctx.beginPath(); ctx.moveTo(9, 2); ctx.lineTo(41, 33); ctx.stroke();
                ctx.globalCompositeOperation = 'source-over'; ctx.lineWidth = 3;
                ctx.beginPath(); ctx.moveTo(9, 2); ctx.lineTo(41, 33); ctx.stroke();
            }
        }
    }
    FocusCaption {
        anchors.horizontalCenter: parent.horizontalCenter
        y: card.height + (motion.zoom - 1) * card.height / 2 + 8
        width: 448
        text: card.caption
        focusAmount: card.focusLight
        restingInk: card.theme.noteColor
    }
}
