import QtQuick 2.9
import QtMultimedia 5.6
import "snoopy/Yard" 1.0

Item {
    function start(folder) {
        if (!overlay.openRing(folder + "/frames")) return;
        video.source = "file://" + folder + "/video.mov";
        video.play();
    }
    Video {
        id: video
        anchors.fill: parent
        muted: true
        volume: 0
    }
    Matte {
        id: overlay
        anchors.fill: parent
    }
}
