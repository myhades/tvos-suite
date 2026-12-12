import QtQuick 2.9
import QtMultimedia 5.6

Video {
    property var saver
    property bool frameReady: false
    property string playedSource
    onPositionChanged: if (saver && playbackState === MediaPlayer.PlayingState && position > 0) {
        if (playedSource !== String(source)) {
            playedSource = String(source);
            saver.aerials.notePlayback(source);
        }
        frameReady = true;
    }
    source: saver && saver.playing ? saver.queue[saver.current] || '' : ''
    muted:!saver || !saver.voiced
    volume:saver && saver.voiced ? saver.sceneVolume : 1
    fillMode:VideoOutput.PreserveAspectCrop
    autoPlay:true
    onStatusChanged: {
        if (!saver || !saver.playing) return;
        if (status===MediaPlayer.EndOfMedia) {
            if (saver.queue.length===1) { seek(0); play(); } else saver.advance();
        } else if (status===MediaPlayer.InvalidMedia) saver.stop();
    }
}
