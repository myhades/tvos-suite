import QtQuick 2.9
import TvosSuite.Preview 1.0

Item {
    id: screen
    property string clip: ""
    property string mediaId: ""
    property bool sound: false
    onSoundChanged: if (player.item) player.item.setSound(sound)
    property Item poster
    readonly property bool playing: !!player.item && (player.item.ready || fade.running) && !finished
    property bool finished: false
    layer.enabled: playing
    layer.smooth: true

    function prepare(url, art, id) {
        if (clip === url) return
        player.active = false
        player.opacity = 0
        mediaId = id
        poster = art
        clip = url
        finished = false
        hold.restart()
    }
    Timer { id: hold; interval: 4000; onTriggered: player.active = true }
    ShaderEffectSource { anchors.fill: parent; sourceItem: screen.poster; visible: player.opacity < 1 }
    Loader {
        id: player
        anchors.fill: parent
        active: false
        opacity: 0
        sourceComponent: ShelfVideo {
            onReadyChanged: if (ready) { fade.to = 1; fade.restart() }
            onEnded: { fade.to = 0; fade.restart() }
        }
        onLoaded: {
            item.setSound(screen.sound)
            item.play(screen.clip, screen.mediaId)
        }
    }
    NumberAnimation {
        id: fade
        target: player; property: "opacity"; duration: 360
        easing.type: Easing.InOutSine
        onStopped: if (to === 0) { screen.finished = true; player.active = false }
    }
}
