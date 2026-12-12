import QtQuick 2.9
import "../ui"

Item {
    id: panel
    property var center
    property real motion
    readonly property var media: center.media || ({})
    property double now: Date.now()
    readonly property double elapsed: Math.min(media.duration || 0, (media.position || 0) +
        (media.playing && media.sampledAt ? Math.max(0, now-media.sampledAt) : 0))
    function stamp(ms) {
        var seconds = Math.floor(Math.max(0, ms) / 1000);
        return Math.floor(seconds/60) + ':' + ('0' + seconds%60).slice(-2);
    }
    Timer {
        interval: 250; running: panel.visible && panel.center.opened && !!panel.media.playing && panel.media.duration > 0
        repeat: true; onTriggered: panel.now = Date.now()
    }
    onMediaChanged: now = Date.now()
    CenterSurface {
        x: -24; width: 480; height: 288; radius: 57; continuous: true
        center: panel.center; motion: panel.motion
    }
    CenterButton {
        id: song
        x: 0; y: 23; width: 432; height: 98; radius: 26
        center: panel.center; motion: panel.motion
        selected: !!panel.media.app && center.row===0 && center.page==='media'
        interactive: !!panel.media.app
        onPointed: if (center.page==='media') center.row=0
        onActivated: center.mediaAppRequested(panel.media.app)
        Image {
            x: 16; anchors.verticalCenter: parent.verticalCenter
            width: 67; height: 67; smooth: true; mipmap: true; fillMode: Image.PreserveAspectFit
            source: panel.media.art || panel.media.appIcon || '../../assets/ui/now-playing.png'
            Image {
                visible: !!panel.media.art && !!panel.media.appIcon
                anchors.right: parent.right; anchors.bottom: parent.bottom
                width: 27; height: 19; smooth: true; mipmap: true; source: panel.media.appIcon || ''
            }
        }
        Column {
            x: 101; width: 311; anchors.verticalCenter: parent.verticalCenter
            UiText {
                width: parent.width; elide: Text.ElideRight; font.pixelSize: 26; font.weight: Font.DemiBold
                color: song.selected ? '#181819' : 'white'
                text: Ui.spaced(panel.media.title || panel.media.name || Ui.text('Now Playing'))
            }
            UiText {
                width: parent.width; elide: Text.ElideRight; font.pixelSize: 22; font.weight: Font.Medium
                color: song.selected ? '#85000000' : '#b3ffffff'
                visible: !!text; text: Ui.spaced(panel.media.artist || (panel.media.title ? panel.media.name : '') || '')
            }
        }
    }
    Rectangle {
        x: 0; y: 148; width: 432; height: 6; radius: 3; color: '#54ffffff'
        visible: panel.media.duration > 0
        Rectangle {
            height: parent.height; radius: 3; color: '#e6ffffff'
            width: parent.width * panel.elapsed / Math.max(1,panel.media.duration || 0)
        }
        UiText { y: 13; text: panel.stamp(panel.elapsed); color: '#b3ffffff'; font.pixelSize: 17 }
        UiText { y: 13; anchors.right: parent.right; text: '−' + panel.stamp(panel.media.duration-panel.elapsed); color: '#b3ffffff'; font.pixelSize: 17 }
    }
    Repeater {
        model: 3
        Item {
            x: 85 + 96 * index; y: 199; width: 70; height: 63
            readonly property bool selected: index===1 && panel.center.page==='media' &&
                                            panel.center.row===(panel.media.app ? 1 : 0)
            Rectangle {
                anchors.fill: parent; radius: height/2; color: 'white'; opacity: parent.selected ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 110 } }
            }
            Canvas {
                id: symbol
                anchors.centerIn: parent; width: 30; height: 30
                property bool paused: !panel.media.playing
                property color ink: index!==1 ? '#66ffffff' : parent.selected ? '#181819' : 'white'
                onPausedChanged: requestPaint()
                onInkChanged: requestPaint()
                onPaint: {
                    var ctx = getContext('2d');
                    ctx.clearRect(0,0,30,30); ctx.fillStyle=ink;
                    if (index===1 && !paused) {
                        ctx.fillRect(5,3,7,24); ctx.fillRect(18,3,7,24); return;
                    }
                    ctx.save();
                    if (index===0) { ctx.translate(30,0); ctx.scale(-1,1); }
                    if (index===1) {
                        ctx.beginPath(); ctx.moveTo(6,3); ctx.lineTo(26,15); ctx.lineTo(6,27); ctx.closePath(); ctx.fill();
                    } else {
                        for (var offset=1; offset<20; offset+=14) {
                            ctx.beginPath(); ctx.moveTo(offset,6); ctx.lineTo(offset+15,15); ctx.lineTo(offset,24); ctx.closePath(); ctx.fill();
                        }
                    }
                    ctx.restore();
                }
            }
            MouseArea {
                anchors.fill: parent; enabled: index===1 && panel.center.page==='media'
                hoverEnabled: panel.center.pointerEnabled
                onPositionChanged: panel.center.row=panel.media.app ? 1 : 0
                onClicked: panel.center.mediaToggleRequested()
            }
        }
    }
}
