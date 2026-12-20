import QtQuick 2.9
import "../screensaver/aerials"
import Qt.labs.folderlistmodel 2.1
import "../ui"
import "../home"
import "../shelf"
import "../home/HomeMotion.js" as AppMotion
import "../design/motion"
import "SaverMotion.js" as Motion

Item {
    id: saver
    property var host
    readonly property string environment: host && host.sceneEnvironment || "{}"
    property url directory
    property var download
    property bool foreground: true
    property bool canIdle: false
    property string phase: 'idle'   // idle | loading | entering | playing | leaving
    readonly property bool playing: phase !== 'idle'
    readonly property bool moving: phase === 'entering' || phase === 'leaving'
    readonly property bool entering: phase === 'entering'
    readonly property bool leaving: phase === 'leaving'
    property string origin: 'home'
    property url backdropSnapshot
    property bool showBackdropSnapshot: false
    readonly property bool homeMotion: origin === 'home' && (moving || phase === 'playing')
    readonly property bool external: origin === 'external' && playing
    readonly property real elapsed: clock.elapsed
    readonly property real wallZoom: !homeMotion ? 1 : leaving ?
        wakeWallZoom + (1 - wakeWallZoom) * AppMotion.sample(Motion.wallGrow, elapsed) : 1 - .19 * AppMotion.sample(Motion.wallShrink, elapsed)
    readonly property real wallInk: !homeMotion ? 1 : leaving ?
        wakeWallInk + (1 - wakeWallInk) * AppMotion.sample(Motion.wallReveal, elapsed) : 1 - AppMotion.sample(Motion.wallHide, elapsed)
    readonly property real drawerOffset: !homeMotion ? 0 : leaving ?
        (1 - AppMotion.sample(Motion.drawerRise, elapsed)) * wakeDrawerOffset : AppMotion.sample(Motion.drawerDrop, elapsed) * drawerDistance
    readonly property real statusInk: !homeMotion ? 1 : leaving ?
        wakeStatusInk + (1 - wakeStatusInk) * AppMotion.sample(AppMotion.returnStatusInk, Math.max(0, elapsed - 125)) :
        1 - AppMotion.sample(AppMotion.launchStatusInk, elapsed)
    readonly property real statusScale: !homeMotion ? 1 : .8 + .2 * (leaving ?
        wakeStatusScale + (1 - wakeStatusScale) * AppMotion.sample(AppMotion.returnStatusScale, Math.max(0, elapsed - 125)) :
        1 - AppMotion.sample(AppMotion.launchStatusScale, elapsed))
    readonly property real saverZoom: !homeMotion ? 1 : leaving ?
        wakeSaverZoom + (1.19 - wakeSaverZoom) * AppMotion.sample(Motion.saverDepart, elapsed) : 1 + .19 * (1 - AppMotion.sample(Motion.saverSettle, elapsed))
    readonly property real backdropZoom: appEffect.backdropScale
    readonly property real drawerInk: !homeMotion ? 1 : leaving ?
        wakeDrawerInk + (1-wakeDrawerInk)*AppMotion.blend(0,80,elapsed) :
        1-AppMotion.blend(154,208,elapsed)
    property real drawerDistance: .27
    property var interruptedEntry: null
    property real wakeWallInk: 1
    property real wakeWallZoom: 1
    property real wakeDrawerOffset: 0
    property real wakeDrawerInk: 1
    property real wakeStatusInk: 1
    property real wakeStatusScale: 1
    property real wakeSaverZoom: 1
    signal finished(bool external)
    property var queue: []
    property int current: 0
    property bool video: false
    property bool voiced: false
    readonly property string snoopySound: host.prefs.snoopySound || 'On'
    readonly property real sceneVolume: snoopySound === 'Off' ? 0 : snoopySound === 'Reduced' ? 0.25 : 1
    property bool silentSession: false
    readonly property bool soundEnabled: voiced && sceneVolume > 0 && !silentSession && !preparingExit &&
        !(host.media && host.media.playing) && (entering || phase === 'playing')
    property var snoopy: host.snoopySource
    readonly property var snoopyPackages: ({base:'Base Scenes',theater:'Voiced Theater',extra:'Additional Scenes'})
    function snoopyPackageName(key) { return Ui.text(snoopyPackages[key] || 'Snoopy'); }
    signal snoopyFailed(string key, string message)
    signal snoopyRemovalFinished(string key, string error)
    Connections {
        target: saver.snoopy
        onRemovalFinished: saver.snoopyRemovalFinished(arguments[0],arguments[1])
        onLibraryChanged: saver.changed()
        onFailed: saver.snoopyFailed(arguments[0],arguments[1])
    }
    property string selection: host.prefs.saverSelection || 'Aerials'
    property int minutes: host.prefs.saverMinutes === undefined ? 2 : Number(host.prefs.saverMinutes)
    readonly property alias aerials: aerialLibrary
    readonly property string photoFolder: decodeURIComponent(String(photos.folder))
        .replace(/^file:\/\/(?:localhost)?/, '').replace(/^\/([A-Za-z]:\/)/, '$1')
    readonly property var shuffleModes: ['Aerials', 'Memories & Slideshows', 'Snoopy'].filter(function(mode) {
        return !missingContent(mode);
    })
    signal changed()

    AerialLibrary {
        id: aerialLibrary
        directory: saver.directory
        host: saver.host
        download: saver.download
        rotationIdle: saver.foreground && saver.canIdle && !saver.playing
        onChanged: saver.changed()
    }
    FolderListModel {
        id: photos; folder: String(saver.directory) + '/photos'
        nameFilters: ['*.jpg','*.jpeg','*.png','*.webp','*.JPG','*.JPEG','*.PNG','*.WEBP']
        showDirs: false
        onCountChanged: saver.changed()
    }
    function missingContent(mode) {
        if (mode === 'Snoopy') return snoopy && snoopy.installed ? '' : 'Download the base scenes for “Snoopy” first.';
        if (mode === 'Memories & Slideshows') return photos.count ? '' : 'Add photos to the photos folder first.';
        if (mode === 'Shuffle') return shuffleModes.length ? '' : 'Download aerials or Snoopy, or add photos to use Shuffle.';
        return aerials.playable.length ? '' : 'Download and include at least one aerial first.';
    }
    function start(only, from, drawerInGrid, mediaPlaying) {
        if (playing || host.nativeSaverActive) return false;
        var mode = only || selection;
        if (mode === 'Shuffle') {
            if (!shuffleModes.length) return false;
            mode = shuffleModes[Math.floor(Math.random() * shuffleModes.length)];
        }
        if (missingContent(mode)) return false;
        voiced = mode === 'Snoopy';
        // Do not open an audio output over an existing media session.
        silentSession = !!mediaPlaying || !!(host.media && host.media.playing);
        if (voiced && host.onTv && !host.previewReturn) host.refreshMedia();
        video = mode !== 'Memories & Slideshows';
        var list = [];
        if (mode === 'Aerials') list = aerials.playable.slice();
        else if (!video) {
            for (var p = 0; p < photos.count; ++p) list.push(String(photos.get(p, 'fileURL')));
        }
        for (var n = list.length - 1; n > 0; --n) {
            var j = Math.floor(Math.random() * (n + 1)), tmp = list[n];
            list[n] = list[j]; list[j] = tmp;
        }
        queue = list;
        current = 0;
        prepare(from, drawerInGrid);
        return true;
    }
    function prepare(from, drawerInGrid) {
        origin = from || 'home';
        interruptedEntry = null;
        drawerDistance = drawerInGrid ? 1.05 : .27;
        phase = 'loading';
    }
    function reveal() {
        if (phase !== 'loading') return;
        showBackdropSnapshot = sourceFrame.status === Image.Ready;
        clock.play(origin === 'home' ? Motion.saverSettle.duration : appEffect.openingDuration);
        phase = 'entering';
    }
    property bool preparingExit: false
    property string exitReason: ''
    function stop(reason) {
        if (!playing || leaving || preparingExit) return;
        exitReason = reason || 'dismissed';
        if (phase === 'loading') { finish(); return; }
        if (voiced && player.item && player.item.yardLive && !entering) {
            preparingExit = true;
            player.item.freezeForExit();
            return;
        }
        beginExit();
    }
    function beginExit() {
        preparingExit = false;
        if (!playing || leaving) return;
        if (!entering) showBackdropSnapshot = sourceFrame.status === Image.Ready;
        interruptedEntry = appEffect.opening ? appEffect.currentPose() : null;
        wakeWallInk = wallInk;
        wakeWallZoom = entering ? wallZoom : .77;
        wakeDrawerOffset = drawerOffset;
        wakeDrawerInk = entering ? drawerInk : 1;
        wakeStatusInk = statusInk;
        wakeStatusScale = (statusScale - .8) / .2;
        wakeSaverZoom = saverZoom;
        clock.play(origin === 'home' ? Motion.drawerRise.duration : appEffect.closingDuration);
        phase = 'leaving';
    }
    function finish(reason) {
        if (!playing) return;
        preparingExit = false;
        var wasExternal = external;
        if (voiced && player.item && player.item.endSession)
            player.item.endSession(reason || exitReason || 'finished');
        exitReason = '';
        clock.stop();
        phase = 'idle';
        queue = [];
        finished(wasExternal);
    }

    // The TV's shell uses the LG no-operation timer across both Home and apps.
    readonly property bool idleEnabled: !host.onTv && foreground && minutes > 0
    function activity() {
        aerials.rotation.activity();
        if (idleEnabled && !playing) idle.restart();
    }
    function advance() {
        current = (current + 1) % Math.max(1, queue.length);
        if (slides.item) slides.item.showPhoto();
    }
    Timer {
        id: idle
        interval: Math.max(1,saver.minutes)*60000
        repeat: true
        running: saver.idleEnabled && !saver.playing
        onTriggered: if (saver.canIdle) saver.start('', 'home', saver.host.grid)
    }
    // A broken decoder must not leave a transparent, input-blocking overlay.
    Timer { interval: 8000; running: saver.phase === 'loading'; onTriggered: saver.finish('startup-timeout') }
    MotionClock {
        id: clock
        onFinished: if (saver.entering) saver.phase = 'playing'; else if (saver.leaving) saver.finish()
    }
    onForegroundChanged: if (!foreground && playing && !external) finish('lost-focus')
    visible:playing
    clip: true

    Image {
        id: sourceFrame
        anchors.fill: parent
        source: saver.backdropSnapshot
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: appEffect.visible && saver.showBackdropSnapshot
        scale: appEffect.backdropScale
        // Hand the covered card back to the live surface near the end.
        opacity: appEffect.closing ? 1-AppMotion.blend(.84,1,saver.elapsed/appEffect.closingDuration) : 1
    }
    Item {
        id: content
        anchors.fill: parent
        visible: saver.moving || saver.phase === 'playing'
        scale: saver.saverZoom
        Rectangle { anchors.fill: parent; color: 'black' }
        Loader {
            id: player
            anchors.fill:parent; active:saver.playing && saver.video
            source: active ? (saver.voiced ? saver.host.snoopyPlayer : saver.host.aerialPlayer) : ''
            onLoaded: item.saver = saver
            onStatusChanged: if (status === Loader.Error) saver.stop()
        }
        Connections {
            target: player.item
            onFrameReadyChanged: if (player.item.frameReady) saver.reveal()
        }
        Loader {
            id: slides
            anchors.fill: parent
            active: saver.playing && !saver.video
            onLoaded: item.showPhoto()
            sourceComponent: Backdrop {
                width: content.width; height: content.height
                artSize: Qt.size(width, height)
                fitPhotos: true
                showShelfScrim: false
                property int skipped: 0
                function showPhoto() {
                    var file = saver.queue[saver.current];
                    if (file) show({key: file, src: file, appId: 'slideshow', style: 'carousel',
                                    turn: {direction: 1, automatic: true}});
                }
                onShown: saver.reveal()
                onLoadFailed: {
                    if (saver.phase === 'loading' && !shownScene) {
                        if (++skipped < saver.queue.length) Qt.callLater(saver.advance);
                        else Qt.callLater(saver.stop);
                    }
                }
            }
        }
    }
    ShaderEffectSource {
        id: playbackTexture
        visible: false
        sourceItem: appEffect.visible ? content : null
        hideSource: appEffect.visible
        smooth: true
    }
    UntargetedTransition {
        id: appEffect
        anchors.fill: parent
        opening: saver.origin !== 'home' && saver.entering
        closing: saver.origin !== 'home' && saver.leaving
        elapsed: saver.elapsed
        interruptedEntry: saver.interruptedEntry
        surface: playbackTexture
    }
    Timer {
        interval: 8000; repeat: true
        running: saver.phase === 'playing' && !saver.video && saver.queue.length > 1
        onTriggered: saver.advance()
    }
}
