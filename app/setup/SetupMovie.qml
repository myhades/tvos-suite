import QtQuick 2.9
import QtMultimedia 5.6

Item {
    id: movie
    property alias source:video.source
    readonly property alias position:video.position
    readonly property alias duration:video.duration
    property bool playing: false
    property bool frameReady: false
    property bool failed:false
    onPlayingChanged: {
        if (playing) video.play();
        else if (frameReady) video.pause();
    }
    Video {
        id:video
        anchors.fill:parent
        muted:true
        volume:0
        fillMode:VideoOutput.PreserveAspectCrop
        autoPlay:true
        function checkFrame() {
            if (hasVideo && position>0 && !movie.frameReady) {
                movie.frameReady=true;
                if (!movie.playing) pause();
            }
        }
        onPositionChanged: checkFrame()
        onHasVideoChanged: checkFrame()
        onStatusChanged: if (status===MediaPlayer.InvalidMedia || status===MediaPlayer.NoMedia) movie.frameReady=false
        onErrorChanged: if (error!==MediaPlayer.NoError) {
            movie.failed=true;
            movie.frameReady=false;
            console.warn("Setup background playback failed", error, errorString);
        }
    }
}
