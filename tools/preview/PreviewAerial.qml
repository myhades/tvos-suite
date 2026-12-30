import QtQuick 2.9
import "../../app/ui"
import TvosSuite.Preview 1.0

Loader {
    id: view
    property var saver
    readonly property bool frameReady: !!item && item.frameReady
    sourceComponent: !saver || !saver.playing ? undefined : saver.voiced ? scene : aerial
    Component {
        id: scene
        SceneVideo {
            readonly property string environment: view.saver ? view.saver.environment : "{}"
            readonly property bool audible: !!view.saver && view.saver.soundEnabled
            onAudibleChanged: setSound(audible)
            Component.onCompleted: start(view.saver.snoopy, view.saver.silentSession ? 0 : view.saver.sceneVolume, JSON.parse(environment), view.saver.opening, Accessibility.mono)
            onEnvironmentChanged: updateEnvironment(JSON.parse(environment))
            Component.onDestruction: close()
            onFailed: { console.warn('Scene playback:', arguments[0]); if (view.saver) view.saver.stop(); }
        }
    }
    Component {
        id: aerial
        AerialVideo {
            id: video
            readonly property bool frameReady: hasFrame
            source: view.saver && view.saver.playing ? view.saver.queue[view.saver.current] || '' : ''
            onFrameReadyChanged: if (frameReady && view.saver) view.saver.aerials.notePlayback(source)
            onEnded: if (view.saver) {
                if (view.saver.queue.length === 1) video.replay();
                else view.saver.advance();
            }
            onFailed: { console.warn('Aerial playback:', arguments[0]); if (view.saver) view.saver.stop(); }
        }
    }
}
