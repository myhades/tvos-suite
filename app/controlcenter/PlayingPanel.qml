import QtQuick 2.9
import "../ui"

Item {
    id: panel
    property var center
    property real motion
    readonly property var media: center.media || ({})
    property double now: Date.now()
    readonly property double elapsed: !center.hasMediaTime ? 0 : Math.min(media.duration || 0, (media.position || 0) +
        (media.playing && media.sampledAt ? Math.max(0, now-media.sampledAt) : 0))
    function stamp(ms) {
        var seconds = Math.floor(Math.max(0, ms) / 1000);
        var hours = Math.floor(seconds/3600), minutes = Math.floor(seconds/60)%60;
        return (hours ? hours + ':' + ('0'+minutes).slice(-2) : minutes) + ':' + ('0' + seconds%60).slice(-2);
    }
    Timer {
        interval: 250; running: panel.visible && panel.center.opened && !!panel.media.playing && panel.center.hasMediaTime
        repeat: true; onTriggered: panel.now = Date.now()
    }
    function buttonAt(index) { return !index && media.app ? song : transport.itemAt(1); }
    onMediaChanged: now = Date.now()
    CenterSurface {
        x: -24; width: 480; height: panel.center.mediaPanelHeight; radius: 64; continuous: true
        center: panel.center; motion: panel.motion
    }
    CenterButton {
        id: song
        Accessible.name: panel.media.title || Ui.text("Playback")
        x: 0; y: 23; width: 432; height: 96; radius: 38; layout: "center"; nested: 1; rimVisibility: emphasis
        center: panel.center; motion: panel.motion
        selected: !!panel.media.app && center.row===0 && center.page==='media'
        interactive: !!panel.media.app
        onPointed: if (center.page==='media') center.row=0
        onActivated: center.mediaAppRequested(panel.media.app)
        Item {
            x: 16; anchors.verticalCenter: parent.verticalCenter
            width: 64; height: 64
            Rectangle {
                anchors.fill: parent; radius: 15
                visible: cover.status !== Image.Ready
                color: song.selected ? "#18000000" : "#20ffffff"
            }
            RoundedImage {
                id: cover
                anchors.fill: parent; radius: 15
                source: panel.media.art || ""
                visible: status === Image.Ready
            }
            AppArtwork {
                x: 33; y: 46; width: 36; height: 22; radius: 5
                app: ({ id: panel.media.app, tile: panel.media.appIcon })
                visible: ready
            }
        }
        Column {
            x: 96; width: 320; anchors.verticalCenter: parent.verticalCenter
            UiText {
                width: parent.width; textFormat: Text.PlainText; maximumLineCount: 1; elide: Text.ElideRight; font: Style.face(26, Font.Medium)
                color: song.selected ? '#181819' : 'white'
                text: Ui.spaced(panel.media.title || Ui.text('Playback'))
            }
            UiText {
                width: parent.width; textFormat: Text.PlainText; maximumLineCount: 1; elide: Text.ElideRight; font: Style.face(24, Font.Normal)
                color: song.selected ? '#85000000' : '#b3ffffff'
                visible: !!text; text: Ui.spaced(panel.media.artist || panel.media.name || '')
            }
        }
    }
    Rectangle {
        x: 0; y: 150; width: 432; height: 6; radius: 3; color: '#54ffffff'
        visible: panel.center.hasMediaTime
        Rectangle {
            height: parent.height; radius: 3; color: '#e6ffffff'
            width: parent.width * panel.elapsed / Math.max(1,panel.media.duration || 0)
        }
        UiText { y: 13; text: panel.stamp(panel.elapsed); color: '#b3ffffff'; font: Style.mediaTime }
        UiText { y: 13; anchors.right: parent.right; text: '-' + panel.stamp(panel.media.duration-panel.elapsed); color: '#b3ffffff'; font: Style.mediaTime }
    }
    Repeater {
        id: transport
        model: 3
        Item {
            x: 75 + 96 * index; y: panel.center.mediaPanelHeight-112; width: 90; height: 90
            Accessible.name: available ? Ui.text(panel.media.playing ? "Pause" : "Play") : ""
            readonly property bool available: index===1 && panel.center.canToggleMedia
            readonly property bool selected: available && panel.center.page==='media' &&
                                            panel.center.row===(panel.media.app ? 1 : 0)
            Rectangle {
                anchors.fill: parent; radius: height/2; color: 'white'; opacity: parent.selected ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 110 } }
            }
            Canvas {
                id: symbol
                anchors.centerIn: parent
                width: 144; height: 144; scale: 1/3; smooth: true
                property bool paused: !panel.media.playing
                property color ink: !parent.available ? '#60ffffff' : parent.selected ? '#181819' : 'white'
                onPausedChanged: requestPaint()
                onInkChanged: requestPaint()
                onPaint: {
                    var ctx = getContext('2d');
                    ctx.save();
                    ctx.clearRect(0,0,width,height);
                    ctx.scale(3,3);
                    ctx.fillStyle=ink;
                    if (index===1 && !paused) {
                        ctx.beginPath();
                        ctx.roundedRect(6,0,15,48,4,4);
                        ctx.roundedRect(27,0,15,48,4,4);
                        ctx.fill();
                    } else {
                        if (index===0) { ctx.translate(48,0); ctx.scale(-1,1); }
                        if (index===1) { ctx.translate(12,7); ctx.scale(1.55,1.42); }
                        else ctx.translate(2,12);
                        for (var i=0; i<(index===1 ? 1 : 2); ++i) {
                            ctx.beginPath();
                            ctx.moveTo(0,3);
                            ctx.quadraticCurveTo(0,-1,4,1);
                            ctx.lineTo(19,10);
                            ctx.quadraticCurveTo(23,12,19,14);
                            ctx.lineTo(4,23);
                            ctx.quadraticCurveTo(0,25,0,21);
                            ctx.closePath(); ctx.fill();
                            ctx.translate(21,0);
                        }
                    }
                    ctx.restore();
                }
            }
            MouseArea {
                anchors.fill: parent; enabled: parent.available && panel.center.page==='media'
                hoverEnabled: panel.center.pointerEnabled
                onPositionChanged: panel.center.row=panel.media.app ? 1 : 0
                onClicked: panel.center.mediaToggleRequested()
            }
        }
    }
}
