import QtQuick 2.9
import "../design/materials"
import "../shelf"
import "../shelf/ShelfScene.js" as ShelfScene
import "../ui"
import "../profiles"
import "../data/Locale.js" as Locale
import "../data/Store.js" as Store
import "../data/Tmdb.js" as Tmdb

// The shelf and Dock are needed only when Home or its snapshot can be seen.
Item {
    id: screen
    readonly property alias library: library
    readonly property alias menu: appMenu
    readonly property alias folders: folderMenu

    // Created once, either with Home or on the first return from a cold overlay.
    function initialize() {
        Store.shelfGuide();
        if (session.initialIndex) {
            session.iconPackApps = session.initialIndex.pack;
            session.iconPackRead = true;
        } else session.readIconPack();
        session.loadTmdbKey();
        session.tmdbContext = Locale.context(session.localeOptions());
        session.cacheFresh = session.loadCache();
        session.sources = Store.get('inputInventory', []) || [];
        session.readSources();
        var launchKind = (session.launchParams || {}).activateType;
        session.stagingGrid = !session.coveredStartup && !session.grid &&
            (session.pickerFirst || launchKind === "recents" || (!!session.initialIndex && (!launchKind || launchKind === "home")));
        if (session.initialIndex) {
            session.appsText = session.initialIndex.text;
            session.installed = session.initialIndex.installed;
            session.inventoryReadOnce = true;
            session.updateApps(false, session.initialIndex);
        } else {
            session.updateApps();
            session.readApps();
        }
        var p = session.launchParams || {};
        session.openAt(Math.max(0, session.launchFocus(p)));
    }
    ShelfLibrary {
        id: library
        diskCache: session.onTv && !session.previewReturn
        onCacheRequested: if (session.onTv && !session.previewReturn)
            session.call('luna://com.webos.settingsservice/setSystemSettings',
                      {app_id:session.appId, category:'tvos-suite', settings:{shelfCache:request}}, function(reply) {
                if (!reply || !reply.returnValue) library.lastRequest = '';
            })
        apps: session.apps
        discovery: session.tmdbItems
        overrides: session.shelfOverrides
        tracking: screen.tracking
        feedFile: session.shelfFeedFile
        fetchArtwork: !session.prefs.tmdbOff && (session.tmdbState === "ready" || session.tmdbState === "offline" || session.tmdbState === "checking")
        limit: session.localeOptions().posterNumber
        language: session.localeOptions().language
        apiKey: session.prefs.tmdbOff ? '' : session.tmdbKey
        selectedApp: session.apps[session.shelfApp] ? session.apps[session.shelfApp].id : ''
        onViewsChanged: Qt.callLater(session.reconcileShelf)
    }
    // The device feed can arrive after the initial discovery cache read.
    readonly property string retentionPolicy: Object.keys(Object.assign({}, library.feeds, library.overrides))
        .filter(function(id) { return library.retentionFor(id) !== 168 * 3600000; })
        .sort().map(function(id) { return id + ":" + library.retentionFor(id); }).join("|")
    onRetentionPolicyChanged: if (session.surface === screen) session.cacheFresh = session.loadCache()

    // A changed adapter can request discovery after the first reveal has already run.
    readonly property string discoveryIds: session.apps.filter(function(app) {
        var feed = library.overrides[app.id] || library.feeds[app.id];
        if (!app.tmdb || !feed) return false;
        if (feed.source === 'tmdb') return true;
        var view = feed.fallback && feed.fallback.source === 'tmdb' && library.views[app.id];
        return view && (!view.items.length || view.usingFallback);
    }).map(function(app) { return app.id; }).join('|')
    onDiscoveryIdsChanged: {
        if (session.tmdbAsked && !session.prefs.tmdbOff && discoveryIds &&
                discoveryIds.split('|').some(function(id) { return !session.tmdbItems[id]; }))
            Qt.callLater(session.refreshTmdb);
    }
    // Fetch once during warm-up. Poll only while the card can use changes.
    // Refresh a stale model once the return transition has landed. Keep
    // short visits and the hidden preload free of repeated catalogue reads.
    readonly property bool tracking: !session.away && !saver.playing && !appMotion.drawsCard && !recentTasks.visible
    property double suspendedAt: 0
    onTrackingChanged: {
        if (!tracking) suspendedAt = Date.now();
        else if (suspendedAt) {
            var elapsed = Date.now() - suspendedAt;
            suspendedAt = 0;
            if (session.onTv && elapsed >= sourcesPoll.interval) session.readSources();
            if (session.watchInventory && elapsed >= appsPoll.interval) session.readApps();
            if (elapsed >= appsPoll.interval) library.refreshFeed();
            if (elapsed >= mediaPoll.interval) refreshDiscovery();
        }
    }
    Timer { id: sourcesPoll; interval: 3000; repeat: true; running: screen.tracking && session.onTv; onTriggered: session.readSources() }
    Timer { id: appsPoll; interval: 10000; repeat: true; running: screen.tracking && session.watchInventory; onTriggered: session.readApps() }
    Timer {
        id: mediaPoll
        interval: 300000; repeat: true; running: screen.tracking && (!!session.tmdbKey || session.tmdbState === "offline") && !session.prefs.tmdbOff
        onTriggered: screen.refreshDiscovery()
    }
    function refreshDiscovery() {
        if (session.tmdbState === "offline") { session.loadTmdbKey(); return; }
        if (!session.tmdbKey || session.prefs.tmdbOff) return;
        var ids = Object.keys(session.tmdbDates);
        if (!ids.length || ids.some(function(id){return Date.now()-session.tmdbDates[id] >= Math.min(Tmdb.TTL,library.retentionFor(id)/2);}))
            session.refreshTmdb();
    }

    AppMenu {
        lightAppearance: session.lightWall
        id: appMenu
        onRevealChanged: session.openFolderForRenameWhenReady()
        primary: true
        parent: menuScene; z: 2
        inactive: folderMenu.shown
        sceneSource: launcherScene
        onVisibleChanged: if (!visible) {
            if (session.restoringMenuFocus) menuFocusDelay.restart();
            confirmDialog.present(true);
        }
        onHovered: index = row
        onActivated: { folderMenu.shown = false; index = row; session.menuActivate(); }
    }

    AppMenu {
        lightAppearance: session.lightWall
        id: folderMenu
        parent: underlying; z: 1
        sceneSource: menuScene
        onHovered: index = row
        onActivated: { index = row; session.menuActivate(); }
    }

    readonly property alias tiles: tileRepeater
    readonly property alias wall: backdrop
    readonly property alias shelves: shelfFaces
    readonly property alias pictures: firstPictures
    readonly property alias cards: wallPictures
    readonly property alias rewind: rewindPicture
    readonly property bool statusVisible: status.visible && statusReveal.visible
    readonly property real statusWidth: statusVisible && status.opacity>.95 ? status.width : 0
    readonly property real statusLayoutWidth: status.width
    readonly property alias avatar: passiveAvatar
    function faceAt(i) { return faces.itemAt(i); }

    // A folder move can reveal a row while the previous backdrop is still
    // dissolving. Use the same staged layout as a normal Dock dwell, once
    // the outgoing face has actually faded out.
    Timer {
        readonly property Item spare: shelfFaces.current >= 0 ? faces.itemAt(1 - shelfFaces.current) : null
        interval: 16
        readonly property var pendingRow: backdrop.queued && backdrop.queued.style === "row" &&
            !backdrop.turning && spare && !spare.active && !spare.visible && !spare.faceOpacity ?
            backdrop.queued : null
        onPendingRowChanged: if (pendingRow) restart(); else stop()
        onTriggered: if (pendingRow) spare.prepare(pendingRow)
    }
    // Use the dwell interval for the next row, never the visible/outgoing face.
    // A quick key repeat just retargets the timer.
    Timer {
        running: shelfTimer.running
        interval: Math.floor(session.shelfDwellMs / 2)
        onTriggered: {
            var i = session.selected;
            if (!shelfTimer.running || session.mode !== 'home' || session.editing || i === session.shelfApp ||
                session.tmdbStyle(i) !== 'row' || !session.pictureReady(i) || backdrop.turning) return;
            var face = faces.itemAt(1 - shelfFaces.current);
            if (face && !face.active && !face.visible && !face.faceOpacity)
                face.prepare(ShelfScene.scene(session.apps[i], i, 'row', session.itemsOf(i), 0, 0, 0, true));
        }
    }

    Item {
        id: shelfBackground
        // Reuse static shelf pixels across focus changes. Live layers still
        // invalidate on artwork changes. Avoid an extra pass during travel.
        layer.enabled: !backdrop.turning && !session.carouselFull && !settings.open &&
                       (!appMotion.moving || appMotion.phase === 'closing')
        layer.smooth: true
        parent: homeScene; z: -2; anchors.fill: parent
        opacity: arrival.waiting ? 1 : (session.pickerOpen ? 1 : arrival.wallpaperLight) * saver.wallInk
    }
    Loader {
        id: folderGlass
        anchors.fill: parent; visible: false
        // The second row peeks out below the Dock. Deeper folders only
        // sample while the drawer is entering, visible or settling.
        readonly property int firstFolder: session.apps.findIndex(function (app) { return !!app.folder; })
        active: firstFolder >= 0 && (firstFolder < 2 * session.cols || session.grid ||
                session.gridProgress > 0 || session.editing || session.visualEdit || (layoutSettle.running && !layoutSettle.profileChange) || folderGrid.blocking)
        sourceComponent: PosterBlur { scene: shelfBackground }
    }
    Backdrop {
        parent: shelfBackground; z: -1
        id: backdrop
        player: session.shelfPlayer
        previewSound: session.carouselFull && session.shelfVisible && !controlCenter.blocking
        canPlay: !!String(player) && screen.tracking && session.shelfVisible && arrival.finished &&
                 !session.editing && !session.grid && session.selected === session.shelfApp &&
                 (session.mode === 'home' || session.mode === 'shelf') && !controlCenter.blocking &&
                 !appMenu.visible && !confirmDialog.blocking && !folderGrid.blocking
        arrivalZoom: arrival.zoom * saver.wallZoom
        settlingArrival: arrival.waiting || arrival.elapsed < 80
        lightAppearance: session.lightWall
        showShelfScrim: !session.carouselFull
        detailShade: session.filmDetailOpacity
        gridFrost: session.gridFrost
        gridShade: session.gridShade
        frostLevel: settings.open ? 1 : 0
        onShown: { session.shownScene = scene; shelfFaces.display(scene, front); session.scheduleCarousel(); }
        onTurningChanged: if (!turning && session.carouselFull && !session.filmDetails && pagerIdle.running) pagerIdle.arm()
        onBridgeFinished: {
            var app = session.apps[session.shelfApp];
            if (app && app.id === provider && session.page === 1 && session.selected === session.shelfApp &&
                    !session.grid && !session.editing && session.style === 'carousel') {
                session.page = 0;
                session.render({direction: -1, automatic: true, landing: true});
            }
        }
        Behavior on frostLevel { NumberAnimation { duration: 400 } }
    }

    Item {
        id: homeLayer
        parent: homeScene
        anchors.fill: parent
        transform: Translate { y: session.height * (arrival.drawerOffset + saver.drawerOffset) }
        // Image.Ready does not upload the texture. Draw the real tiles as
        // they arrive, behind the black start frame, before the entrance begins.
        opacity: arrival.waiting ? 1 : (session.pickerOpen ? 1 : arrival.drawerLight) * saver.drawerInk
        Rectangle {
            parent: homeScene
            anchors.fill: parent
            z: 1
            visible: arrival.waiting
            color: "black"
        }

        // ---- Clock + avatar pill ----
        Item {
            id: statusReveal
            // Keep the live capsule out of the frozen Home texture. Its glass
            // samples the moving card edge and the switcher background together.
            parent: recentTasks.visible ? session : menuScene
            anchors.fill: parent
            z: recentTasks.visible ? recentTasks.z + 1 : 1
            enabled: !recentTasks.visible
            readonly property bool returningHome: recentTasks.exiting && !!recentTasks.destination &&
                                                  recentTasks.destination.id===session.appId
            opacity: appMotion.statusInk * saver.statusInk
            visible: arrival.chromeReady && opacity > 0 && (!recentTasks.visible || returningHome ||
                     recentTasks.item.origin===session.appId)
        }
        Item {
            id: status
            parent: statusReveal
            z: 1 // Above the entire moving shelf and drawer, including during the pill's exit.
            x: 1920 - 50 - width
            y: 50
            property real mediaReveal: session.mediaActive ? 1 : 0
            Behavior on mediaReveal { NumberAnimation { duration: 240; easing.type: Easing.InOutCubic } }
            property real quietReveal: session.prefs.doNotDisturb ? 1 : 0
            readonly property bool timerActive: session.deviceStatus.seconds > 0
            onTimerActiveChanged: if (timerActive) timerHold.stop(); else timerHold.restart()
            Timer { id: timerHold; interval: 500 }
            property real timerReveal: timerActive || timerHold.running ? 1 : 0
            Behavior on timerReveal {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
            }
            Behavior on quietReveal { NumberAnimation { duration:195; easing.type:Easing.OutCubic } }
            // The passive status indicators occupy 60-point slots on the 1080p Home layout.
            readonly property real indicatorSlot: 60
            // Dock, app menu and switcher all drop the extra glyphs before the
            // clock closes the gap to the avatar. A handoff keeps the original bounds.
            readonly property real presence: controlCenter.opened || session.noticeOwnsSlot ? 1 :
                                             opacity * statusReveal.opacity
            readonly property real slotWidth: indicatorSlot * Math.max(0,(presence-.26)/.74)
            readonly property real indicatorInk: Math.max(0,(presence-.63)/.37)
            width: statusRow.width + 26
            height: 60
            transformOrigin: Item.Right
            property real modeScale: 1
            scale: modeScale * appMotion.statusScale * saver.statusScale
            opacity: 1
            visible: opacity > 0
            state: !arrival.chromeReady || session.pickerOpen ? "awaitingArrival" :
                   session.statusShown && (!recentTasks.visible || statusReveal.returningHome) &&
                   (!session.noticeOwnsSlot || (session.slotProgress>=0 && session.slotProgress<.7)) ? "" : "concealed"
            states: [
                State { name: "concealed"; PropertyChanges { target: status; modeScale: 0.80; opacity: 0 } },
                State { name: "awaitingArrival"; extend: "concealed" }
            ]
            transitions: [
                Transition {
                    to: "concealed"
                    NumberAnimation { property: "modeScale"; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.26,0.24,0.14,1,1,1] }
                    NumberAnimation { property: "opacity"; duration: 260; easing.type: Easing.Bezier; easing.bezierCurve: [0.31,0.27,0.17,0.91,1,1] }
                },
                Transition {
                    to: ""
                    NumberAnimation { property: "modeScale"; duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.19,0.02,0.22,1,1,1] }
                    NumberAnimation { property: "opacity"; duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.23,0.15,0.22,1,1,1] }
                }
            ]
            StatusGlass {
                anchors.fill: parent
                opacity:session.outgoingStatus ? 0 : 1-Math.min(1,Math.max(0,session.slotProgress)*4)
                scene: opacity>0 && status.visible && statusReveal.visible ?
                           (recentTasks.visible ? recentTasks : shelfBackground) : null
                sampleScale: status.scale
                origin: Qt.point(status.x + status.width * (1 - sampleScale),
                                 status.y + status.height * (1 - sampleScale) / 2)
            }
            MouseArea { anchors.fill: parent; onClicked: session.toggleControlCenter() }
            Item {
                id: statusRow
                width: Math.ceil(indicators.width) + 10 + passiveAvatar.width
                parent: session.outgoingStatus || status
                opacity: session.outgoingStatus || session.slotProgress <= 0 ? 1 : 0
                x: session.outgoingStatus ? passiveAvatar.width / 2 - width : status.width - width - 6
                height: status.height
                Item {
                    id: indicators
                    width: clockLabel.implicitWidth + status.slotWidth * (status.mediaReveal + status.quietReveal + status.timerReveal)
                    height: parent.height
                    UiText {
                        id: clockLabel
                        text: clock.text
                        anchors.verticalCenter: parent.verticalCenter
                        font: Style.homeClock
                        color: Qt.rgba(1, 1, 1, 0.60)
                    }
                    SleepTimerGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        x: indicators.width + 22 - status.slotWidth
                        width: 27; height: 27
                        opacity: status.timerReveal * status.indicatorInk
                        visible: opacity > 0; scale: .8 + .2 * status.timerReveal
                        device: session.deviceStatus
                        ink: Qt.rgba(1,1,1,.6)
                    }
                    PlaybackGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        x: clockLabel.width + 21
                        width: 27; height: 27
                        opacity: status.mediaReveal * status.indicatorInk
                        visible: opacity > 0
                        scale: 0.78 + 0.22 * opacity
                        playing: !!session.media.playing && session.statusShown && !session.away
                    }
                    SymbolIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        x: clockLabel.width + 22 + status.slotWidth * status.mediaReveal
                        width: 25; height: 25
                        opacity:status.quietReveal * status.indicatorInk; visible:opacity>0; scale:.8+.2*opacity
                        profile:"status"; glyph:'moon-fill'
                    }
                }
                Rectangle {
                    id: passiveAvatar
                    anchors.right: parent.right
                    width: 48; height: 48; radius: 24
                    anchors.verticalCenter: parent.verticalCenter
                    antialiasing: true
                    opacity: controlCenter.item && controlCenter.item.usesStatusAvatar ? 0 : 1
                    gradient: Gradient { GradientStop { position: 0; color: '#8e8e93' } GradientStop { position: 1; color: '#48484a' } }
                    Image {
                        id: avatarImage
                        anchors.fill: parent
                        source: session.initial ? '' : '../../assets/ui/profile-avatar.png'
                        sourceSize: Qt.size(96, 96)
                        visible: false
                    }
                    ShaderEffect {
                        anchors.fill: parent
                        visible: !session.initial
                        property variant source: avatarImage
                        fragmentShader: "
                            varying highp vec2 qt_TexCoord0;
                            uniform sampler2D source;
                            uniform lowp float qt_Opacity;
                            void main() {
                                highp float edge = (0.5 - distance(qt_TexCoord0, vec2(0.5))) * 48.0;
                                gl_FragColor = texture2D(source, qt_TexCoord0) * (clamp(edge + 0.5, 0.0, 1.0) * qt_Opacity);
                            }"
                    }
                    ProfileAvatar {
                        visible:!!session.currentProfile; anchors.fill:parent
                        person:session.currentProfile; caption:false
                    }
                }
            }
        }

        // Keep at most the Dock's first recommendations and the selected grid app decoded.
        Image {
            id: rewindPicture
            visible: false; asynchronous: true; sourceSize: backdrop.artSize; fillMode: Image.PreserveAspectCrop
            source: {
                var items = session.itemsOf(session.shelfApp);
                return session.mode === 'home' && session.style === 'carousel' && items.length > 2 &&
                       session.page === items.length - 1 ? items[1].backdrop : '';
            }
        }
        // Warm other apps after the entrance ends. Moving focus takes
        // priority, and Welcome preloads all of these behind its spinner.
        Repeater {
            id: firstPictures
            model: session.cols + 1
            Image {
                readonly property int appIndex: index < session.cols ? index : session.shelfApp >= session.cols ? session.shelfApp : -1
                visible: false; asynchronous: true; cache: true
                fillMode: Image.PreserveAspectCrop; sourceSize: backdrop.artSize
                source: appIndex >= 0 && (session.preload || appIndex === session.shelfApp || appIndex === session.selected) ? session.firstPicture(appIndex) : ''
                onStatusChanged: {
                    if (status === Image.Ready) session.showReadyPicture(appIndex);
                    else if (status === Image.Error && session.tmdbStyle(appIndex) === 'row')
                        session.shelfImageFailed(session.itemsOf(appIndex)[0], source);
                }
            }
        }
        // At most three cards fit across the screen. The first uses the backdrop's existing texture.
        Repeater {
            id: wallPictures
            model: 2 * (session.cols + 1)
            Image {
                readonly property int groupIndex: Math.floor(index / 2)
                readonly property int appIndex: groupIndex < session.cols ? groupIndex : session.shelfApp >= session.cols ? session.shelfApp : -1
                readonly property var recommendation: session.tmdbStyle(appIndex) === 'row' ?
                    session.itemsOf(appIndex)[1 + index % 2] : null
                source: (session.preload || appIndex === session.shelfApp || appIndex === session.selected) && recommendation && recommendation.card || ''
                onStatusChanged: if (status === Image.Error) session.shelfImageFailed(recommendation, source)
                sourceSize: Qt.size(1280, 720); fillMode: Image.PreserveAspectCrop
                visible: false; asynchronous: true
            }
        }
        // The shelf app's TMDB logos, fetched ahead (TitleMark's decode width and fill mode: the image cache keys on both): each
        // show's title is ready when the carousel flips to it, instead of its name showing until the logo downloads.
        Repeater {
            // The front face loads its own logo. Don't enqueue the rest ahead of the visible app icons.
            model: session.preload && session.tmdbStyle(session.shelfApp) === 'carousel' ? session.itemsOf(session.shelfApp).map(function (it) { return it.logo || ''; }) : []
            Image { visible: false; asynchronous: true; source: modelData; sourceSize.width: 700; fillMode: Image.PreserveAspectFit }
        }
        // Keep the requested image alive until the new scene has acquired it.
        // Replacing a JS-array model on key-down used to drop both neighbours.
        Repeater {
            model: 2
            Image {
                visible: false; asynchronous: true; sourceSize: backdrop.artSize; fillMode: Image.PreserveAspectCrop
                source: {
                    var scene = session.shownScene;
                    if (!session.preload || !scene || !scene.item || scene.style !== 'carousel' || scene.appId !== (session.apps[session.shelfApp] || {}).id) return '';
                    var items = session.itemsOf(session.shelfApp), n = items.length;
                    return n > 1 ? items[(scene.pageIndex + (index ? n-1 : 1)) % n].backdrop : '';
                }
            }
        }
        Column {
            id: shelfHint
            z: 0.5
            anchors.horizontalCenter: parent.horizontalCenter
            // Keep the text and arrow together through the entire exit.
            property bool full: true
            onOnChanged: if (on) full = Store.showShelfInstruction()
            y: session.barY - (full ? 69 : 41)
            spacing: 5
            readonly property bool carouselVisible: !!session.shownScene && session.shownScene.style === 'carousel' &&
                !!session.shownScene.item && (session.mode === 'home' || session.editing)
            readonly property bool settled: session.gridProgress === 0 && ((!session.returningToDock && session.shelfDirection !== 0) ||
                (!!session.apps[session.selected] && !!session.shownScene && session.apps[session.selected].id === session.shownScene.appId))
            readonly property bool on: arrival.finished && carouselVisible && (session.editing || settled) && !settings.open && !folderGrid.blocking && !confirmDialog.blocking
            opacity: arrival.finished ? hintFade.progress * saver.wallInk : 0
            visible: opacity > 0
            TimedBlend { id: hintFade; active: shelfHint.on; inMs: 480; outMs: session.grid ? 145 : 480 }
            ShelfHintArrow {
                anchors.horizontalCenter: parent.horizontalCenter
                background: backdrop
                screenX: shelfHint.x + x
                screenY: shelfHint.y + y
            }
            UiText {
                visible: shelfHint.full
                text: Ui.text('Swipe up for full screen')
                font: Style.face(22, Font.DemiBold)
                color: Qt.rgba(1, 1, 1, 0.72)
            }
        }

        Item {
            id: shelfFaces
            parent: shelfBackground; anchors.fill: parent
            scale: arrival.zoom * saver.wallZoom
            property int current: -1
            property Item currentFace
            readonly property bool brandReady: !!currentFace && !!currentFace.scene && (!currentFace.scene.mark || currentFace.brandLoaded)
            function display(scene, layer) {
                var old = currentFace;
                // Browsing within a wall keeps its card delegates, scroll and keyboard focus.
                if (old && old.scene && (old.scene.key === scene.key || (scene.style === 'row' &&
                    old.scene.style === 'row' && old.scene.appId === scene.appId))) {
                    old.scene = scene;
                    old.pictureLayer = layer;
                    return;
                }
                if (old) old.active = false;
                current = current === 0 ? 1 : 0;
                currentFace = faces.itemAt(current);
                if (currentFace) currentFace.enter(scene, layer);
            }
            Repeater {
                id: faces; model: 2
                // The initial backdrop can arrive before an asynchronously
                // instantiated shelf face. Give that face the pending scene.
                onItemAdded: if (index === shelfFaces.current && session.shownScene) {
                    shelfFaces.currentFace = item;
                    item.enter(session.shownScene, backdrop.front);
                }
                ShelfFace {
                    hiddenPoster: appMotion.hiddenTile
                    landingInk: appMotion.landingInk
                    parent: backdrop.wallDissolve && pictureLayer ? pictureLayer : shelfFaces
                    groupWithPicture: backdrop.wallDissolve
                    immediateAppearance: backdrop.settlingArrival
                    homeView: session
                }
            }
            function cardAt(area, x, y) {
                var face = current >= 0 ? faces.itemAt(current) : null;
                return face && face.visible && face.wall ? face.cardAt(area, x, y) : -1;
            }
        }

        // A stationary pointer must not acquire a card when a new wall slides underneath it.
        MouseArea {
            id: shelfPointer
            width: session.width; height: 770
            enabled: (session.mode === 'home' || (session.mode === 'shelf' && session.style === 'row')) &&
                !session.menuApp && !session.restoringMenuFocus && !session.settingsOpenNow() && !session.editing && !session.visualEdit
            hoverEnabled: session.pointerEnabled
            property point last: Qt.point(-1, -1)
            onEntered: last = Qt.point(mouseX, mouseY)
            onExited: last = Qt.point(-1, -1)
            onPositionChanged: {
                var moved = last.x >= 0 && (mouse.x !== last.x || mouse.y !== last.y);
                last = Qt.point(mouse.x, mouse.y);
                if (moved && session.interactiveShelf === 'row') selectCard(mouse.x, mouse.y);
            }
            function selectCard(x, y) {
                var index = shelfFaces.cardAt(shelfPointer, x, y);
                if (index < 0) return false;
                if (session.mode !== 'shelf' || index !== session.card) {
                    session.card = index; session.setMode('shelf'); session.render();
                }
                return true;
            }
            onClicked: {
                if (session.interactiveShelf === 'carousel') session.enterShelf();
                else if (session.interactiveShelf === 'row' && selectCard(mouse.x, mouse.y)) session.press();
            }
        }

        MouseArea {
            anchors.fill: parent
            visible: session.carouselFull
            hoverEnabled: session.pointerEnabled
            onPositionChanged: if (session.pointerEnabled) pagerIdle.arm()
            onClicked: { if (!session.filmDetails) session.press(); else pagerIdle.arm(); }
        }

        Repeater {
            model: 2
            FilmPage {
                pictureLayer: backdrop.layerAt(index)
                homeView: session
            }
        }
        FilmPager {
            onScreen: session.carouselFull && (session.filmDetails || pagerIdle.running)
            count: session.carouselFull ? session.itemsOf(session.shelfApp).length : 0
            background: backdrop
            onNavigate: session.shelfKey(step < 0 ? Qt.Key_Left : Qt.Key_Right, false)
        }

        // ---- Dock glass (moves with the Dock row) ----
        Shadow {
            x: dockGlass.x - extent
            y: dockGlass.y - extent + dy
            shapeW: dockGlass.width; shapeH: dockGlass.height
            radius: dockGlass.radius; rightRadius: dockGlass.rightRadius
            blur: 44; dy: 4; strength: 0.035
        }
        Glass {
            id: dockGlass
            layer.enabled: ((!session.grid && !settings.open && !appMotion.moving) ||
                            controlCenter.blocking || appMenu.visible || appMotion.phase === 'closing') && !session.externalCenter
            layer.smooth: true
            sampleScale: 1 / (arrival.zoom * saver.wallZoom)
            screenX: (x - session.width/2) * sampleScale + session.width/2
            screenY: (y + session.height * (arrival.drawerOffset + saver.drawerOffset) - session.height/2) * sampleScale + session.height/2
            property Item firstTile
            property Item lastTile
            function syncEnds() {
                firstTile = tileRepeater.itemAt(0);
                lastTile = tileRepeater.itemAt(session.cols - 1);
            }
            readonly property real leftLift: firstTile ? firstTile.scaleLight : 0
            readonly property real rightLift: lastTile ? lastTile.scaleLight : 0
            x: session.barX - 11 * leftLift
            y: session.barY + session.dockShift
            width: session.width - x - (session.barX - 11 * rightLift)
            height: 230
            lightA: backdrop.back.brightness; sharpA: backdrop.back.sharp; frostA: backdrop.back.frost
            lightB: backdrop.front.brightness; sharpB: backdrop.front.sharp; frostB: backdrop.front.frost
            shiftA: backdrop.back.pictureShift; shiftB: backdrop.front.pictureShift
            pageDirection: backdrop.pageDirection; pageEdge: backdrop.pageEdge
            fade: backdrop.mix
            radius: 71 - 9 * leftLift
            rightRadius: 71 - 9 * rightLift
            // Sample the same frost as the backdrop throughout drawer travel.
            frosted: Math.max(backdrop.frostLevel, session.gridFrost)
        }

        // ---- App icons: the Dock row and the grid below it ----
        Rectangle {
            anchors.fill: parent; z: 1
            color: "black"; opacity: appMenu.shown && !folderGrid.blocking ? 0.30 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        Connections {
            target: appModel
            onRowsMoved: Qt.callLater(dockGlass.syncEnds)
        }
        Repeater {
            id: tileRepeater
            // With asynchronous incubation count can already equal the model
            // size while itemAt() is null. Wait for delegates to actually exist.
            property int instantiated: 0
            // The Dock follows the actual end tiles, including insertions that
            // shift an existing tile into the last column.
            onItemAdded: {
                instantiated++;
                if (index < session.cols) Qt.callLater(dockGlass.syncEnds);
            }
            onItemRemoved: {
                instantiated--;
                if (index < session.cols) Qt.callLater(dockGlass.syncEnds);
            }
            model: appModel
            delegate: Tile {
                id: tileItem
                transitionOpacity: appMotion.hiddenTile === tileItem ? appMotion.landingInk : 1
                readonly property int r: Math.floor(index / session.cols)
                app: session.appById[aid] || ({})
                visible: !app.gap
                departing: !!(session.profileDepartures && session.profileDepartures[aid]) || !!session.fadingRemovals[aid] || !!(session.pendingMove && !session.pendingMove.source && session.pendingMove.id === aid)
                enabled: !departing
                appearOnInsert: !!session.profileDepartures || !!(session.arrivingMove && !session.arrivingMove.target && session.arrivingMove.id === aid)
                folderContent: folderComponent
                incubateFolder: r >= 2 && !session.coveredStartup && !session.editing && !session.visualEdit && !focused &&
                                session.gridProgress < 0.1
                property real layoutColumn: index % session.cols
                property real layoutRow: r
                Behavior on layoutColumn { enabled: session.editing || layoutSettle.running; ReorderAnimation {} }
                Behavior on layoutRow { enabled: session.editing || layoutSettle.running; ReorderAnimation {} }
                readonly property real dockY: session.dockTop + session.dockShift
                readonly property real gridY: session.gridTop + session.gridShift
                x: session.marginX + layoutColumn * (session.tileW + session.gap)
                y: layoutRow < 1 ? dockY + (gridY - dockY) * layoutRow : gridY + (layoutRow - 1) * session.rowPitch
                inGrid: r > 0
                focused: index === session.focusIndex
                editing: session.editing
                suppressLabel: session.restoringMenuFocus
                readonly property bool ownsMenu: focused && !!session.menuApp && session.menuApp.id === app.id
                menuSelected: ownsMenu && appMenu.shown
                holding: focused && !folderGrid.blocking && (session.pressTarget === 'held' || (ownsMenu && !appMenu.shown) || (pointer.pressed && !session.menuApp && !session.editing && !session.visualEdit))
                pressed: focused && session.pressTarget === 'tile'
                MouseArea {
                    anchors.fill: parent
                    id: pointer
                    pressAndHoldInterval: session.longPressMs
                    hoverEnabled: session.pointerEnabled
                    onPressed: { backSaverDelay.stop(); saver.activity(); session.selectStarted = Date.now(); }
                    onReleased: dragHold.stop()
                    onCanceled: dragHold.stop()
                    onPressAndHold: {
                        if (session.editing || session.visualEdit || session.settingsOpenNow() || session.menuApp || session.restoringMenuFocus) return;
                        session.focusTile(index);
                        session.openAppMenu();
                        if (session.menuApp) dragHold.arm(session.menuApp.id);
                    }
                    property point last: Qt.point(-1, -1)
                    function screenPoint(x, y) {
                        var p = mapToItem(null, x, y);
                        return Qt.point(Math.round(p.x), Math.round(p.y));
                    }
                    onEntered: last = screenPoint(mouseX, mouseY)
                    onExited: last = Qt.point(-1, -1)
                    onPositionChanged: {
                        var g = screenPoint(mouse.x, mouse.y);
                        var moved = last.x >= 0 && (g.x !== last.x || g.y !== last.y);
                        last = g;
                        if (!moved) return;
                        backSaverDelay.stop();
                        saver.activity();
                        session.touchEditTimer();
                        session.pointerLive = true;
                        if (!session.editing && !session.menuApp && !session.restoringMenuFocus && Date.now() > session.pointerLockUntil && !session.settingsOpenNow()) session.focusTile(index);
                    }
                    onClicked: {
                        if (session.settingsOpenNow() || session.menuApp || session.restoringMenuFocus) return;
                        session.touchEditTimer();
                        if (session.editing) { session.placeEditApp(index); return; }
                        if (session.visualEdit) { session.chooseEditApp(index); return; }
                        session.focusTile(index);
                        session.press();
                    }
                }
            }
        }

    }
    // Compile a deep folder once in the surface context,
    // off the GUI thread, without recreating it when staging finishes.
    property Component folderComponent: null
    function prepareFolder() {
        if (folderComponent || folderGlass.firstFolder < 0) return;
        folderComponent = session.stagingGrid && folderGlass.firstFolder >= 2 * session.cols
            ? Qt.createComponent("HomeFolder.qml", Component.Asynchronous)
            : Qt.createComponent("HomeFolder.qml");
    }
}
