import QtQuick 2.9
import QtMultimedia 5.6

Item {
    property alias source: player.source
    readonly property real frameAspect: output.sourceRect.width/Math.max(1,output.sourceRect.height)
    readonly property bool hasFrame: output.sourceRect.height>0 && player.hasVideo && player.playbackState===MediaPlayer.PlayingState
    MediaPlayer { id: player; muted: true; autoPlay: true }
    VideoOutput { id: output; anchors.fill: parent; source: player; fillMode: VideoOutput.Stretch }
}
