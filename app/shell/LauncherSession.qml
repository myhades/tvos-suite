import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import "../home/AppInventory.js" as AppInventory
import "../profiles/ProfileActions.js" as ProfileActions
import "../profiles/Profiles.js" as Profiles
import "../home/HomeControls.js" as HomeControls
import "../home/HomeLocale.js" as HomeLocale
import "../home/HomeSettingsActions.js" as HomeSettingsActions
import "../home/LaunchActions.js" as LaunchActions
import "../home/NavigationActions.js" as NavigationActions
import "../home/OrganizeApps.js" as OrganizeApps
import "../home/SaverActions.js" as SaverActions
import "../home/ShelfActions.js" as ShelfActions
import "../camera"
import "../design/materials/BackdropRegion.js" as Region
import "../design/materials"
import "../design/motion"
import "../design/motion/Curves.js" as Curves
import "../controlcenter"
import "../home"
import "../data"
import "../folders"
import "../settings"
import "../screensaver"
import "../shelf"
import "../ui"
import QtQuick.Window 2.3
import "../data/Catalog.js" as Cat
import "../data/Store.js" as Store
import "../data/Tmdb.js" as Tmdb
import "../data/TopShelf.js" as TopShelf
import "../data/Locale.js" as Locale
import "../data/Regions.js" as Regions
import "../data/Messages.js" as Messages
import "../data/HomeAppearance.js" as HomeAppearance
import "../shelf/ShelfMotion.js" as Motion
import "../shelf/ShelfScene.js" as ShelfScene
import "../design/focus/FocusMotion.js" as FocusMotion

// One shared session for the webOS windows and the desktop preview. Owns the
// inventory, device state, media, companion, input routing and surface lifetimes.
Item {
    id: session
    width: 1920
    height: 1080
    focus: true

    // Provided by the host: luna.call(uri, payload, callback(result)) and the launch parameters.
    property var luna: null
    property string appId: 'io.github.myhades.tvossuite'
    property var launchParams: ({})
    property string version: ''
    property string previewBuild: ''
    property var shellWindow: null
    readonly property bool externalCenter: !!shellWindow && shellWindow.centerVisible
    // 'tv' (LG webOS) or 'mac' (a desktop build: no LG settings, no installed-app list).
    property string platform: 'tv'
    readonly property bool onTv: platform === 'tv'

    readonly property int cols: Cat.COLS
    readonly property int tileW: 250
    readonly property int gap: 48
    readonly property int marginX: 90
    readonly property int dockTop: 823
    readonly property int gridTop: 1053
    readonly property int rowPitch: 259
    readonly property int cardW: 840
    readonly property int cardGap: 48
    readonly property int barX: 50
    readonly property int barY: 784

    // Delay only the request for new metadata. Decoded artwork can appear on the Dock commit.
    readonly property int carouselMs: 11500
    readonly property int shelfDwellMs: 350
    readonly property int longPressMs: 395
    readonly property int repeatMs: 150

    // ---- State ----
    property var apps: []
    property var appById: ({})
    property var inputById: ({})
    property var candidates: []
    property var initialIndex: null
    property var installed: null
    property int selected: 0
    onSelectedChanged: {
        if (stagingGrid && selected >= appModel.count) finishGrid();
        if (saver) saver.activity();
        if (backSaverDelay) backSaverDelay.stop();
    }
    // Programmatic focus restoration and background inventory updates stay silent.
    property int tileFocusStep: 0
    property url soundDirectory: Qt.resolvedUrl('../../assets/sounds')
    property string mode: 'home'        // home | grid | shelf
    property int shelfApp: 0
    property int page: 0
    property int card: 0
    onCardChanged: if (saver) saver.activity()
    property int pill: 0
    property bool visualEdit: false
    // Freeze the displayed page until a grabbed tile takes a Dock slot.
    property var dragScene: null
    readonly property bool editing: !!dragScene
    property string style: 'none'       // none | carousel | row (what the Top Shelf shows now)
    property var tmdbItems: ({})
    property var tmdbDates: ({})
    readonly property var launcherSettingsApp: appById[Cat.SETTINGS_ID] ||
        candidates.filter(function(a){return a.id === Cat.SETTINGS_ID;})[0] || Cat.knownApp(Cat.SETTINGS_ID)
    property url shelfPlayer: ""
    property var shelfOverrides: ({})
    property url shelfFeedFile: onTv ? Cat.dataUrl('shelf-content.json') : ''
    readonly property var shelfViews: shelfLibrary ? shelfLibrary.views : ({})
    function shelfSourceFor(app) {
        return TopShelf.sourceLabel(app,shelfOverrides[app.id],shelfLibrary.feeds[app.id]);
    }
    function shelfImageFailed(item, url) { shelfLibrary.imageFailed(item, url); }
    readonly property QtObject shelfLibrary: surface ? surface.library : null
    function reconcileShelf() { return ShelfActions.reconcileShelf(); }
    property string revealedId: ''
    property bool tmdbAsked: false
    property bool cacheFresh: false
    readonly property alias access: restrictionsGate
    readonly property bool tasksVisible: recentTasks.visible
    Restrictions {
        id: restrictionsGate
        host: session
        onEnforcedChanged: if (session.currentSettingsPage === "maintenance") {
            maintenancePages.sharingUnlocked = false;
            session.refreshSettings();
        }
    }
    function restoreInputFocus() {
        if (profileSheet.item) profileSheet.item.forceActiveFocus();
        else forceActiveFocus();
    }
    readonly property Preferences prefs: Preferences {}
    property var shownScene: null
    property bool pointerLive: false
    property bool pointerEnabled: true   // Magic Remote hover (off in scripted previews)
    property double pointerLockUntil: 0
    property Item activeFolder: null
    property string renameAfterMenu: ''
    readonly property QtObject folderGrid: activeFolder || closedFolder
    QtObject { id: closedFolder; property bool shown: false; readonly property bool blocking: false }

    Loader {
        id: hoverReader
        parent: controlCenter.opened && controlCenter.item ? controlCenter.item : session
        anchors.fill: parent; z: 6000
        active: !session.access.active && Accessibility.hover && !saver.playing && !nameDialog.visible && !operationLocked &&
                (controlCenter.opened || (!session.away && !appMotion.moving && (arrival.finished || profileSheet.active)))
        sourceComponent: HoverText {
            targetItem: {
                if (controlCenter.opened) return controlCenter.item ? controlCenter.item.hoverItem() : null;
                if (confirmDialog.prepared) return confirmDialog.hoverItem();
                if (profileSheet.item) return profileSheet.item.hoverItem();
                if (recentTasks.visible && recentTasks.item) return recentTasks.item.hoverItem();
                if (folderMenu.shown || appMenu.shown) return (folderMenu.shown ? folderMenu : appMenu).hoverItem();
                if (settings.open && settingsView) return settingsView.currentPanel.hoverItem();
                if (folderGrid.shown) return folderGrid.hoverItem();
                if (mode==="shelf" && surface && surface.shelves.currentFace)
                    return surface.shelves.currentFace.focusedPoster();
                return session.tileAt(session.selected);
            }
            label: {
                if (controlCenter.opened) return targetItem ? targetItem.Accessible.name : "";
                if (confirmDialog.prepared) return confirmDialog.selectedLabel;
                if (profileSheet.item) return profileSheet.item.hoverLabel();
                if (recentTasks.visible && recentTasks.item) return (recentTasks.item.tasks[recentTasks.item.selected] || {}).name || "";
                if (folderMenu.shown || appMenu.shown) {
                    var menu = folderMenu.shown ? folderMenu : appMenu;
                    return (menu.rows[menu.index] || {}).label || "";
                }
                if (settings.open && settingsView) {
                    if (legalLoader.active || settingsView.page.adjustment) return "";
                    var selectedRow=settingsView.currentPanel.selection;
                    var value=typeof selectedRow.value==="function" ? selectedRow.value() : selectedRow.value;
                    return [selectedRow.label,value].filter(Boolean).join("   ");
                }
                if (folderGrid.shown) return Ui.appName(folderGrid.members[folderGrid.selected] || folderGrid.folder);
                if (mode==="shelf") {
                    var entry=itemsOf(shelfApp)[card];
                    if (entry && (entry.name || entry.title)) return entry.name || entry.title;
                }
                return Ui.appName(apps[selected]);
            }
        }
    }

    NavigationFeedback {
        id: navigationFeedback
        directory: Accessibility.mono ? session.soundDirectory + "/mono" : session.soundDirectory
        clicksEnabled: session.prefs.navigationClicks !== false
        effectsEnabled: session.prefs.soundEffectsAndMusic !== false
        screenSaverAudio: saver.soundEnabled
        foreground: (!!session.Window.window && session.Window.window.active) ||
                    (session.pinControlsActive && !!pinnedCamera.Window.window && pinnedCamera.Window.window.active)
        readonly property bool inFolder: session.folderGrid.shown
        readonly property bool onWall: session.mode === 'shelf' && session.style === 'row'
        focusX: {
            if (session.access.active) return 0.5;
            if (profileSheet.item) return 0.5;
            if (session.pinControlsActive) return pinnedCamera.buttonFocusX;
            if (controlCenter.opened) return 0.84;
            if (confirmDialog.prepared) return confirmDialog.singleButton || confirmDialog.stacked ? 0.5 : (confirmDialog.choice ? 0.58 : 0.42);
            if (folderMenu.shown) return (folderMenu.x + folderMenu.width / 2) / session.width;
            if (appMenu.shown) return (appMenu.x + appMenu.width / 2) / session.width;
            if (settings.open) return 0.69;
            if (inFolder) {
                var tile = session.folderGrid.tileAt(session.folderGrid.selected);
                return tile ? tile.mapToItem(session, tile.width / 2, 0).x / session.width : 0.5;
            }
            if (session.carouselFull) return 0.15;
            if (onWall) {
                var face = surface && surface.faceAt(surface.shelves.current);
                if (!face || !face.wall || session.card >= face.wallCount || session.card < 0) return 0.5;
                var centerX = face.offsets[session.card] + TopShelf.cardWidth(face.scene.items[session.card].shape) / 2;
                return (session.marginX + centerX - face.scrollOffset) / session.width;
            }
            return (session.selected % session.cols + 0.5) / session.cols;
        }
        route: {
            if (session.access.active) return "/passcode";
            if (profileSheet.item) return '/profiles/'+profileSheet.item.page;
            if (session.pinControlsActive) return '/camera-pip';
            if (session.renameAfterMenu || (inFolder && session.folderGrid.editNameOnOpen)) return '/folder/input';
            if (controlCenter.opened) return '/control-center';
            var path = inFolder ? '/folder' : session.carouselFull ? '/film/' + session.page + (session.filmDetails ? '/details' : '') : '';
            if (settings.open) path = '/settings/' + settings.stack.map(function (level) { return level.page; }).join('/');
            if (nameDialog.visible) return path + '/input';
            if (confirmDialog.prepared) return path + '/confirm';
            return path;
        }
        menuDepth: controlCenter.opened && controlCenter.item ? controlCenter.item.focusContext : folderMenu.shown ? 2 : appMenu.shown ? 1 : 0
        selection: {
            if (session.access.item) return String(session.access.item.cursor);
            if (profileSheet.item) return String(profileSheet.item.cursor);
            if (session.pinControlsActive) return 'button' + pinnedCamera.selected;
            if (nameDialog.visible) return '';
            if (controlCenter.opened) return controlCenter.item.page + '/' + controlCenter.item.row + (controlCenter.item.audioSlider.focused ? '/volume' : '');
            if (confirmDialog.prepared) return 'button' + confirmDialog.choice;
            if (folderMenu.shown) return 'row' + folderMenu.index;
            if (appMenu.shown) return 'row' + appMenu.index;
            if (settings.open) return 'row' + settingsView.index + (settingsView.currentPanel.audioSlider.focused ? '/volume' : '');
            if (inFolder) return 'member' + session.folderGrid.selected;
            if (session.carouselFull) return 'button' + session.pill;
            if (onWall) return 'poster' + session.card;
            return 'tile' + session.tileFocusStep;
        }
        focusCue: {
            if (session.access.active) return "focus_change_small";
            if (session.pinControlsActive) return 'focus_change_small';
            if (nameDialog.visible || (inFolder && session.folderGrid.editing)) return '';
            if (controlCenter.opened || confirmDialog.prepared || appMenu.shown || settings.open || session.carouselFull ||
                (inFolder && session.folderGrid.selected < 0)) return 'focus_change_small';
            return onWall ? 'focus_change_large' : 'focus_change_app_icon';
        }
    }

    readonly property int focusIndex: {
        if (!arrival.chromeReady || controlCenter.opened) return -1;
        if (folderGrid.blocking && apps[selected] && apps[selected].id === folderGrid.folderId) return selected;
        if (appMotion.phase === 'closing' && appMotion.targeted && !appMotion.posterTarget) return selected;
        return mode === 'shelf' || restoringMenuFocus || confirmDialog.active ||
               (apps[selected] && fadingRemovals[apps[selected].id]) ? -1 : selected;
    }
    property bool returningToDock: false
    // Below two scene pixels the drawer is visually seated at 1080p.
    readonly property bool dockSeated: Math.abs(dockShift) <= 2
    readonly property bool grid: mode === 'grid'
    readonly property bool carouselFull: mode === 'shelf' && style === 'carousel'
    property bool filmDetails: false
    readonly property bool filmTurning: !!backdrop && backdrop.turning
    property real filmDetailOpacity: filmDetails ? 1 : 0
    Behavior on filmDetailOpacity { NumberAnimation { duration: 230; easing.type: Easing.OutQuad } }
    onCarouselFullChanged: {
        if (carouselFull) pagerIdle.arm();
        else { filmDetails = false; pagerIdle.stop(); }
    }
    Timer {
        id: pagerIdle
        repeat: true
        property double deadline: 0
        function arm() { deadline = Date.now() + 5000; interval = 5000; restart(); }
        onTriggered: {
            var remaining = deadline - Date.now();
            if (remaining > 0 && remaining <= 5000) interval = Math.max(1, remaining);
            else stop();
        }
    }
    readonly property int deep: grid && row(selected) >= 3 ? (row(selected) - 2) * rowPitch : 0
    property real gridProgress: 0
    readonly property real gridFrost: Motion.drawerFrostAt(gridProgress)
    readonly property real gridShade: Motion.drawerShadeAt(gridProgress)
    onGridChanged: drawerTravel.retarget(grid ? 1 : 0)
    onEditingChanged: if (editing) finishGrid()
    Timer {
        id: drawerTravel
        interval: 1; repeat: true
        property real from: 0
        property real to: 0
        property double started: 0
        property real duration: 1
        function retarget(target) {
            from = session.gridProgress;
            to = target;
            started = Date.now();
            duration = Math.max(1, Motion.drawer.duration * Math.abs(to - from));
            if (from === to) stop(); else restart();
        }
        onTriggered: {
            var elapsed = Date.now() - started;
            var fraction = elapsed < 0 ? 1 : elapsed / duration;
            session.gridProgress = fraction >= 1 ? to : from + (to - from) * Curves.progressAt(Motion.drawer, fraction);
            if (fraction >= 1) stop();
        }
    }
    property real scrollDepth: deep
    property real shelfShift: carouselFull ? 440 : 0
    property bool seatingReturnFocus: false
    Behavior on scrollDepth {
        enabled: !session.seatingReturnFocus
        FocusScroll { timing: Curves.gridScroll; accelerated: session.fastVerticalHold }
    }
    Behavior on shelfShift { enabled: !session.seatingReturnFocus; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    readonly property real dockShift: -723 * gridProgress - scrollDepth + shelfShift
    readonly property real gridShift: -694 * gridProgress - scrollDepth + shelfShift
    readonly property string interactiveShelf: selected === shelfApp && row(selected) === 0 && shownScene &&
        apps[selected] && shownScene.appId === apps[selected].id && shownScene.item && shownScene.style === style ? style : 'none'
    readonly property bool statusShown: (mode === 'home' || (mode === 'shelf' && style === 'row')) &&
        !editing && !menuApp && (!settings.open || (appMotion.targeted && appMotion.localCard)) &&
        !folderGrid.blocking && !controlCenter.opened &&
        ((!restoringMenuFocus && !confirmDialog.active) || (confirmDialog.keepHomeStatus && !appMenu.visible))

    function row(i) { return Math.floor(i / cols); }

    property string tvRegion: 'US'
    property string tvLanguage: Qt.locale().name.replace('_', '-')
    Binding { target: Ui; property: "language"; when: !session.holdArrival; value: Messages.resolve(session.prefs.uiLanguage, session.tvLanguage) }
    Connections {
        target: Ui
        onLanguageChanged: {
            clock.update();
            if (settings.open) session.refreshSettings();
        }
    }
    property string tvTimeFormat: 'HH12'
    property string tmdbContext: ''
    property int tmdbRequest: 0
    function regionLabel(code) { return HomeLocale.regionLabel(code); }
    function localeOptions() { return Locale.options(prefs, tvRegion, tvLanguage); }
    onTvLanguageChanged: if (sessionReady) localeTimer.restart()
    onTvRegionChanged: if (sessionReady) localeTimer.restart()
    onTvTimeFormatChanged: if (sessionReady) {
        clock.update();
        if (settings.open) refreshSettings();
    }
    function applyLocale() { return HomeLocale.applyLocale(); }
    Timer { id: localeTimer; interval: 250; onTriggered: session.applyLocale() }

    function formatClock(date) { return HomeLocale.formatClock(date); }

    // ---- webOS and desktop presentation ----
    property url saverDirectory: Cat.dataUrl('screensaver')
    property var downloadAerial: null
    property var snoopySource: null
    property url snoopyPlayer: Qt.resolvedUrl('../screensaver/snoopy/SnoopyPlayer.qml')
    property url aerialPlayer: Qt.resolvedUrl('../screensaver/aerials/AerialPlayer.qml')
    MediaSession {
        id: mediaSession
        host: session
        centerOpen: controlCenter.opened
        voicedSaver: saver.playing && saver.voiced
    }
    property alias media: mediaSession.media
    property alias previewMedia: mediaSession.previewMedia
    readonly property alias mediaActive: mediaSession.mediaActive
    function refreshMedia() { mediaSession.refreshMedia(); }
    readonly property alias screenSaver: saver
    property bool nativeSaverActive: false
    property int nativeSaverMinutes: 0
    onNativeSaverActiveChanged: if (nativeSaverActive && saver.playing) saver.finish('system-saver')
    readonly property int firstHomeApp: apps.findIndex(function(app, index) { return index < cols && !app.gap; })
    readonly property bool canArmBackSaver: !away && !settings.open && !controlCenter.blocking &&
        !recentTasks.visible && !folderGrid.blocking && !appMotion.drawsCard && !appMenu.shown &&
        !confirmDialog.blocking && !nameDialog.visible && !editing && !visualEdit &&
        mode === 'home' && firstHomeApp >= 0 && selected === firstHomeApp && !saver.playing
    onCanArmBackSaverChanged: if (!canArmBackSaver) backSaverDelay.stop()
    Timer {
        id: backSaverDelay
        interval: 1000
        onTriggered: if (session.canArmBackSaver) saver.start('', 'home', false)
    }
    function wakeScreenSaver(reason) { return SaverActions.wakeScreenSaver(reason); }
    function askDeleteSnoopyPackage(key) { return SaverActions.askDeleteSnoopyPackage(key); }
    function saverMessage(message) { confirmDialog.alert(Ui.text('Screen Saver'), Ui.text(message)); }
    function showSaverDisabledNotice() { return SaverActions.showSaverDisabledNotice(); }
    function setSaverMinutes(minutes) { return SaverActions.setSaverMinutes(minutes); }
    function askDeleteAerial(id) { return SaverActions.askDeleteAerial(id); }
    Connections {
        target: saver.aerials
        onDownloadFailed: confirmDialog.alert(title ? Ui.text('Unable to Download “%1”',title) : Ui.text('Unable to Download Aerial'),
                                             Ui.text('Check the network connection and available storage, then try again.'))
        onRemovalFailed: confirmDialog.alert(id === 'all' ? Ui.text('Unable to Delete Aerials') :
                                            Ui.text('Unable to Delete “%1”',saver.aerials.title(saver.aerials.entry(id))),
                                            Ui.text('Try again later.'))
    }
    function tryScreenSaver(mode, mediaPlaying) { return SaverActions.tryScreenSaver(mode, mediaPlaying); }
    readonly property bool pickerNeedsStill: saver.minutes>0 && saver.selection!=="Off"
    readonly property Item settingsTexture: stillLoader.item ? stillLoader.item.settingsTexture : null
    readonly property Item saverTexture: stillLoader.item ? stillLoader.item.texture : null
    Loader {
        id: stillLoader
        active: session.preload || saver.wallpaperVisible || !!String(saver.still)
        visible: false
        asynchronous: true
        source: "../screensaver/SaverStill.qml"
        onLoaded: item.frame = Qt.binding(function() { return saver.still; })
    }
    ScreenSavers {
        wallpaperVisible: session.pickerOpen || settings.open
        planEnabled: (session.preload && !session.away) || wallpaperVisible || playing
        onWaking: if (session.shouldPick && !session.away && !settings.open) session.showProfiles(true,-1)
        id: saver
        host: session
        parent: external && session.onTv && !session.previewReturn ? session.shellWindow.saverSurface : session
        anchors.fill: parent
        z: homeMotion ? -1 : 109
        backdropSnapshot: external && session.onTv && !session.previewReturn ? session.shellWindow.saverSnapshot : ''
        onFinished: if (external && session.onTv && !session.previewReturn) session.shellWindow.unmountSaver()
        directory:session.saverDirectory; download:session.downloadAerial
        onSnoopyRemovalFinished: {
            if (error) confirmDialog.alert(Ui.text('Unable to Delete “%1”',snoopyPackageName(key)),Ui.text('Try again later.'));
            else if (key==='base' && selection==='Snoopy') {
                session.setPref('saverMinutes',0);
                changed();
            }
        }
        onSnoopyFailed:confirmDialog.alert(Ui.text('Unable to Download “%1”',snoopyPackageName(key)),Ui.text(message))
        foreground:!session.away && (!Window.window || Window.window.active)
        canIdle: !session.access.active && !session.pickerOpen && !session.operationLocked && !settings.open && !controlCenter.blocking && !appMenu.shown && !confirmDialog.blocking &&
                 !nameDialog.visible && !folderGrid.blocking && !recentTasks.visible && !appMotion.drawsCard &&
                 !session.visualEdit && session.mode !== 'shelf' &&
                 (session.onTv || !session.media.playing || (session.media.audioOnly && session.prefs.saverDuringAudio!==false))
        onChanged:if(settings.open && settings.stack.length && settings.stack[settings.stack.length-1].page.indexOf('saver')===0) session.refreshSettings()
    }
    MouseArea {
        anchors.fill: parent
        z: 110
        visible: saver.playing && (!saver.external || !!session.previewReturn)
        acceptedButtons: Qt.AllButtons
        onPressed: session.wakeScreenSaver('pointer')
        onWheel: session.wakeScreenSaver('wheel')
    }
    function chooseAerials() { if (aerialChooser) aerialChooser.show(); }
    property bool holdArrival: false
    // Welcome and the post-update logo cover the same complete Home load.
    readonly property bool coveredStartup: holdArrival || updateStartup.active
    readonly property bool interactive: !coveredStartup && (pickerOpen ?
        profileSheet.item.inputReady : !arrival.waiting && arrival.inputReady)
    readonly property bool operationLocked: maintenancePages.resetting || updateStartup.active
    readonly property bool canShowHomePrompt: !access.active && arrival.finished && !profileSheet.active && interactive && visible && Window.window && Window.window.active &&
        !away && !settings.open && !appMotion.moving && !appMotion.drawsCard && !controlCenter.blocking &&
        !recentTasks.visible && !appMenu.visible && !nameDialog.visible && !folderGrid.blocking &&
        !visualEdit && !editing && !saver.playing && !nativeSaverActive && !companionPairingActive &&
        !noticeOwnsSlot && !pinControlsActive && !operationLocked && !okDown
    // Keep optional surfaces out of the entire entrance. A real request
    // still finishes its own loader immediately. Covered starts preload everything.
    property bool primeSurfaces: false
    readonly property bool canPreload: !!surface && !pendingRemoteLaunch && !externalCenter &&
                                       !controlCenter.requested && !appMotion.moving && !recentTasks.visible
    readonly property bool preload: primeSurfaces || coveredStartup
    readonly property bool readyToPrime: sessionReady && !preload && (arrival.finished || (pickerOpen && arrival.prepared)) && canPreload
    onReadyToPrimeChanged: if (readyToPrime) Qt.callLater(primeRemaining)
    function primeRemaining() {
        if (!readyToPrime) return;
        primeSurfaces = true;
        controlCenter.prime();
    }
    // Welcome hands off a fully populated grid. A failed optional surface
    // must not trap the user on the setup spinner.
    onArrivalReadyChanged: if (holdArrival && arrivalReady && Window.window) Window.window.update()
    readonly property bool arrivalReady: arrival.prepared && (!coveredStartup ||
        (warmup.finished && settingsHost.status !== Loader.Loading && recentTasks.status !== Loader.Loading &&
         !passive.preparing && !appMotion.preparing && controlCenter.status !== Loader.Loading))
    LauncherWarmup {
        id: warmup
        center: controlCenter
        hud: passive
        inBackground: session.away
        firstScreen: arrival.prepared
        waitingForHome: arrival.waiting
        holding: session.coveredStartup
    }
    HomeArrival {
        id: arrival
        // If a selection beats preloading, keep the greeting with Home's
        // first frame rather than covering the still-visible chooser.
        onWaitingChanged: if (!waiting && session.pickerOpen && profileNotice.pending) {
            profileNotice.pending=false;
            session.announceProfile();
        }
        held: session.coveredStartup || session.pickerPending || session.choosingProfile
        preparingControls: !session.preload && !warmup.finished
        iconsReady: {
            if (!waiting) return true;
            if (session.syncingTiles || !session.iconPackRead || (session.watchInventory && !session.inventoryReadOnce)) return false;
            var count=session.coveredStartup ? session.apps.length : Math.min(session.apps.length,2*session.cols);
            if (!surface || !count || surface.tiles.instantiated<count) return false;
            for (var i=0; i<count; ++i) {
                var t=tileAt(i);
                if (!t || (!session.apps[i].gap && (!t.artReady || t.app.id!==session.apps[i].id))) return false;
            }
            return true;
        }
        ready: !!surface && !!shelfLibrary && !shelfLibrary.reading && !shelfLibrary.readingImages &&
               !!session.shownScene && surface.shelves.brandReady &&
               (!session.firstPicture(session.shelfApp) || !!session.shownScene.item)
    }
    // A cold external panel can start without the poster wall or tile delegates.
    // Once mounted, the same surface supplies transitions and task snapshots.
    property bool panelOnly: !coveredStartup && (launchParams || {}).activateType === "shellCenter"
    // A cold external request owns the foreground until dismissal. Never
    // infer that the card is wanted from a timer or a pending IPC reply.
    onExternalCenterChanged: if (!externalCenter && panelOnly) panelOnly = false
    property bool sessionReady: false
    // Keep the live Home behind the fading picker in the same HUD sample.
    // The picker itself still blurs only Home, never its own output.
    Item {
        // Keep transition cards and the switcher inside the sampled scene,
        // but the HUD and Control Center outside it.
        id: homeStage
        anchors.fill: parent
        z: session.pickerOpen ? 5000 : 0
        Home { id: underlying }
    }
    readonly property alias appMotion: underlying.motion
    Item { id: closedMenu; visible: false; property bool shown: false }
    readonly property Item appMenu: surface ? surface.menu : closedMenu
    readonly property Item folderMenu: surface ? surface.folders : closedMenu
    readonly property alias settingsHost: underlying.settingsLoader
    readonly property alias legalLoader: underlying.legal
    readonly property alias settingsFade: underlying.fade
    readonly property alias surface: underlying.screen
    readonly property Item backdrop: surface ? surface.wall : null
    ListModel { id: appModel }
    function frameRecord(name) { return handoff.frameRecord(name); }
    property alias previewFrames: underlying.previewFrames
    property var launchCover: null
    readonly property bool shareLaunchImage: appMotion.parallelLaunch && !recentTasks.exiting
    readonly property url handoffFrame: recentTasks.exiting && recentTasks.destination ?
                                            (recentTasks.destination.image || '') : appMotion.recentImage
    function interruptLaunchCover() { appMotion.cancel(); }
    function checkUnmappedLaunch() { appMotion.checkUnmappedLaunch(); }
    readonly property alias previewScene: homeStage
    property var previewReturn: null
    readonly property bool externalCover: appMotion.covered
    function launchTile(id) { return LaunchActions.launchTile(id); }
    function tileBounds(tile, landing) { return LaunchActions.tileBounds(tile, landing); }
    function launchBounds(tile) { return LaunchActions.launchBounds(tile); }
    function posterTarget(id, key) { return LaunchActions.posterTarget(id, key); }
    function openingTarget(id) { return LaunchActions.openingTarget(id); }
    function returnTarget(id, local) { return LaunchActions.returnTarget(id, local); }
    readonly property bool waitingForReturnFrame: appMotion.waitingForReturnFrame
    function prepareReturn(owner, image) {
        panelOnly = false;
        return LaunchActions.prepareReturn(owner, image);
    }
    function returnFramePresented() { appMotion.returnFramePresented(); }
    property double activatedFromAppAt: 0
    readonly property bool returningFromHandoff: appMotion.parallelLaunch && appMotion.covered &&
                                                launchCover && !launchCover.engaged
    function becameActive() { return LaunchActions.becameActive(); }
    onAwayChanged: {
        if (!away && pickerPending) Qt.callLater(offerProfiles);
        if (away) { if (access.active) access.cancel(); HomeSettingsActions.leaveRestrictions(); saveAdjustment.flush(); activatedFromAppAt = 0; appMotion.wentAway(); }
        else panelOnly = false;
    }
    function replayArrival() { return LaunchActions.replayArrival(); }
    // Manual ingress. Producers can attach an event JPEG directly as a data URL.
    function ringDoorbell(event, fromHomeAssistant) { return LaunchActions.ringDoorbell(event, fromHomeAssistant); }
    function watchingDoorbell(id) { return LaunchActions.watchingDoorbell(id); }
    function previewTextNotice(title, content) { return LaunchActions.previewTextNotice(title, content); }
    function showNotification(kind, label, picture) { return LaunchActions.showNotification(kind, label, picture); }
    Loader {
        id: localOverlay
        // Keep only the sampler plumbing with the controls. Never capture
        // Home while the overlay is dormant, priming, or in another window.
        readonly property bool sampling: !session.away && !session.externalCenter && controlCenter.requested
        active: controlCenter.active || sampling
        asynchronous: !sampling
        sourceComponent: LocalOverlayScene {
            fullHeight: !!controlCenter.item && controlCenter.item.detailName==="audio" &&
                        (controlCenter.item.page==="audio" || controlCenter.item.morphing) && controlCenter.item.audioHeight>700
            // During the reveal only the glass needs a steady sample. The
            // actual Home scene, tile focus and avatar keep animating.
            holdSample: localOverlay.sampling && !session.previewReturn && !settings.open &&
                        !recentTasks.visible && !appMotion.drawsCard && !profileSheet.active && !nameDialog.visible &&
                        !!backdrop && !backdrop.turning && arrival.finished && !appMotion.moving && !appMenu.visible &&
                        !session.gridProgress && session.mode === "home" && !session.editing &&
                        // Leave the sample live if the focused tile can overlap the glass.
                        session.marginX + (session.selected + 1) * (session.tileW + session.gap) <= Region.field.x &&
                        controlCenter.opened && session.centerShade < 1
            scene: !localOverlay.sampling ? null : holdSample ? underlying.scene : homeStage
            fieldColumns: session.previewReturn && session.shellWindow ? session.shellWindow.sampleColumns : Region.columns
            sampleInterval: session.previewReturn && session.shellWindow ? Math.round(1000 / session.shellWindow.sampleHz) : 0
        }
    }
    readonly property bool passiveGlassActive: passive.glassActive
    property bool floatingHudPending: false
    property Item floatingHudScene
    readonly property bool noticeOwnsSlot: passive.noticeActive
    readonly property Item outgoingStatus: passive.notice ? passive.notice.outgoingStatus : null
    readonly property real slotProgress: passive.notice ? passive.notice.slotProgress : -1
    PassiveHudHost {
        id: passive
        centerBusy: controlCenter.blocking
        volumeOverlay: controlCenter.blocking ? controlCenter : null
        cameraHost: session
        outputGlyph: device.mixGlyph(session.volumeRoute || device.activeOutput || "tv_speaker")
        buttonHint: session.prefs.buttonHint || "LG Magic Remote"
        doNotDisturb: !!session.prefs.doNotDisturb
        cameraFeed: cameraFeedLoader
        cameraPlayer: session.cameraPlayer
        localSurface: session
        floatingSurface: session.floatingHudHost
        centerSurface: session.externalCenter ? session.shellWindow.controls : null
        backdropPending: session.externalCenter ? session.shellWindow.samplePending : session.away && session.floatingHudPending
        localScene: homeStage
        sampledScene: session.externalCenter ? session.shellWindow.liveScene : session.floatingHudScene
        away: session.away
        cameraPinned: session.cameraPinned
        slotReady: session.pickerOpen || session.away || !session.surface || !session.surface.statusVisible
    }

    // ---- webOS ----
    signal previewReloadRequested()
    signal previewResetRequested(string action)
    function previewResetFailed() { maintenancePages.resetFailed(); }
    MaintenanceController {
        id: maintenanceController
        host: session
        client: companion
        settingsOpen: settings.open
    }
    readonly property alias restartingDevice: maintenanceController.restartingDevice
    function restartDevice() { maintenanceController.restartDevice(); }
    function requestStandby() { maintenanceController.requestStandby(); }
    function fileSharing(data, done) {
        if (!companion.address) { done(null); return; }
        companion.request("/ui/file-sharing", data, done);
    }
    function maintenanceRequest(action, data, done) { maintenanceController.maintenanceRequest(action, data, done); }
    function backupPassword(callback, confirm, importing) { return HomeSettingsActions.backupPassword(callback, confirm, importing); }
    function forgetMedia() { return HomeSettingsActions.forgetMedia(); }
    function call(uri, payload, done) { return LaunchActions.call(uri, payload, done); }

    function serviceErrorDetail(result) { return LaunchActions.serviceErrorDetail(result); }
    function reportFailure(title, result, earlierResult) { return LaunchActions.reportFailure(title, result, earlierResult); }
    function nonCardTarget(id) { return LaunchActions.nonCardTarget(id); }
    function openTarget(id, name, request, systemTarget, coverTarget) { return LaunchActions.openTarget(id, name, request, systemTarget, coverTarget); }
    function requestAppLaunch(payload, done) { return LaunchActions.requestAppLaunch(payload, done); }
    function launchTarget(name, payload) { return LaunchActions.launchTarget(name, payload); }
    function openTvSettings() { return LaunchActions.openTvSettings(); }
    function openCenterDestination(destination, fromExternal) { return LaunchActions.openCenterDestination(destination, fromExternal); }

    function openFolder(editName) { return LaunchActions.openFolder(editName); }
    function openFolderForRenameWhenReady() { return LaunchActions.openFolderForRenameWhenReady(); }
    function launch(app) { return LaunchActions.launch(app); }

    function openSystemHome() {
        launchTarget(Ui.text('System Home Screen'), { id: Cat.ESCAPE_ID });
    }

    // ---- TMDB ----
    /* Each user brings their own TMDB API key (free, themoviedb.org/settings/api): /media/internal/tvos_suite/config/tmdb.key on the TV,
       or .preview/tvos_suite/config/tmdb.key on a computer. Without one the Top Shelf shows the apps' own splashes. */
    // A rename wakes the filesystem watcher even when a file keeps its size and name.
    Loader {
        active: session.onTv
        sourceComponent: FolderListModel {
            folder: Cat.dataUrl("")
            nameFilters: ["*.shared"]
            showDirs: false
            property var seen: null
            function sync() {
                if (status !== FolderListModel.Ready) return;
                var next = {};
                for (var i = 0; i < count; ++i) {
                    var name = get(i, "fileName"), topic = name.split("-")[0];
                    next[topic] = name;
                    if (seen && seen[topic] !== name) session.sharedChange(topic);
                }
                seen = next;
            }
            onStatusChanged: Qt.callLater(sync)
            onCountChanged: Qt.callLater(sync)
            onDataChanged: Qt.callLater(sync)
        }
    }
    function sharedChange(topic) {
        if (topic === "sharing") maintenancePages.readSharing();
        if (topic === "profiles") ++Ui.profileRevision;
        if (topic === "photos") saver.refreshPhotos();
        if (topic === "backups" && settings.open && currentSettingsPage === "backups")
            maintenancePages.loadInfo("backups");
        if (!surface) return;
        if (topic === "tmdb") ShelfActions.loadTmdbKey(true);
        if (topic === "icons" && onTv) readApps();
        if (topic === "apps") shelfLibrary.refreshFeed();
    }
    property int keyRead: 0
    property string tmdbKey: ''
    property string tmdbState: "missing"
    property var tmdbCheck: null
    Timer {
        id: tmdbTimeout
        interval: 8000
        onTriggered: {
            var pending = session.tmdbCheck;
            if (!pending) return;
            session.tmdbCheck = null;
            session.tmdbState = "offline";
            pending.abort();
        }
    }
    function toggleTmdb() { ShelfActions.toggleTmdb(); }
    onTmdbStateChanged: if (currentSettingsPage === "apps") refreshSettings()
    function loadTmdbKey() { return ShelfActions.loadTmdbKey(); }
    function loadCache() { return ShelfActions.loadCache(); }
    function refreshTmdb() { return ShelfActions.refreshTmdb(); }

    function tmdbStyle(i) { return ShelfActions.tmdbStyle(i); }
    function styleOf(i) { return apps[i] && apps[i].id === revealedId ? tmdbStyle(i) : 'none'; }
    function itemsOf(i) {
        var app = apps[i];
        return app && shelfViews[app.id] ? shelfViews[app.id].items : [];
    }

    function firstPicture(index) { return ShelfActions.firstPicture(index); }
    function pictureReady(index) { return ShelfActions.pictureReady(index); }
    function wallTexture(slot, index, url) { return ShelfActions.wallTexture(slot, index, url); }
    function armReveal() { if (surface) ShelfActions.armReveal(); }
    function showReadyPicture(index) { return ShelfActions.showReadyPicture(index); }
    function reveal(index) { return ShelfActions.reveal(index); }

    property bool iconPackRead: false
    property bool inventoryReadOnce: false
    property var iconPackApps: ({})
    property url iconPackRoot: Qt.resolvedUrl('../../assets/icon-packs/')
    property var customIcons: ({})
    onCustomIconsChanged: if (apps.length) updateApps()
    property int iconResourceRevision: 0
    property int shelfDirection: 0
    function readIconPack(done) { return ShelfActions.readIconPack(done); }
    function sceneFor(index, forDrag) { return ShelfActions.sceneFor(index, forDrag); }

    // ---- Modes and layout ----
    function setMode(next) {
        if (next !== mode) pointerLockUntil = Date.now() + 480;
        mode = next;
    }

    // Apply the derived state: the Top Shelf style, the scene, the carousel timer.
    function render(turn) { ShelfActions.render(turn); }

    function turnPage(step, automatic) { return ShelfActions.turnPage(step, automatic); }

    function scheduleCarousel() { ShelfActions.scheduleCarousel(); }

    function followFocus() { return ShelfActions.followFocus(); }

    // Keep the entire inventory and order authoritative. Only the delegate
    // model is shorter while Home or a requested overlay is entering.
    property bool stagingGrid: false
    property bool syncingTiles:false
    function syncTiles(ids) {
        if (surface) surface.prepareFolder();
        if (stagingGrid && ids.length <= 2 * cols) stagingGrid = false;
        // Repeater.itemAt() has no change signal for pure moves. Recheck
        // visible artwork once the selected profile's order is in place.
        syncingTiles = arrival.waiting;
        Cat.syncAppModel(appModel, stagingGrid ? ids.slice(0, Math.max(appModel.count, 2 * cols)) : ids);
        syncingTiles = false;
    }
    function finishGrid() {
        if (!stagingGrid) return;
        stagingGrid = false;
        syncTiles(apps.map(function(app) { return app.id; }));
    }
    Timer {
        // The first two rows cover the entrance. Yield between later tiles.
        interval: 16; repeat: true
        running: session.stagingGrid && session.apps.length > 0 && (session.grid || arrival.finished || (session.choosingProfile && arrival.prepared)) && session.canPreload
        onTriggered: {
            if (appModel.count < session.apps.length)
                appModel.append({aid: session.apps[appModel.count].id});
            if (appModel.count >= session.apps.length) session.stagingGrid = false;
        }
    }
    function tileAt(i) { return surface ? surface.tiles.itemAt(i) : null; }

    function move(dx, dy) { return ShelfActions.move(dx, dy); }

    function focusTile(index, dx, dy) { return ShelfActions.focusTile(index, dx, dy); }

    function press() { return NavigationActions.press(); }
    property string pressTarget: ''
    Timer {
        id: pressTimer
        interval: 110
        onTriggered: session.pressTarget = ''
    }

    function gridKey(key) { return NavigationActions.gridKey(key); }

    function commitShelf() { return NavigationActions.commitShelf(); }
    function enterShelf() { return NavigationActions.enterShelf(); }

    function shelfKey(key, back) { return NavigationActions.shelfKey(key, back); }

    // ---- App list ----
    property var sources: []
    function readSources() { return AppInventory.readSources(); }
    function sourcePref(id) { return (prefs.sources || {})[id] || {}; }
    function visibilityLabel(shown) { return Ui.text(shown ? 'Shown' : 'Hidden'); }
    function sourceVisibilityLabel(mode) { return AppInventory.sourceVisibilityLabel(mode); }
    function changeSource(id, key, value) { return AppInventory.changeSource(id, key, value); }
    function storeState() { return AppInventory.storeState(); }
    function saveOrder() { Store.set('order', apps.filter(Cat.movable).map(function (a) { return a.id; })); }
    function isHidden(id) { return Cat.isHidden(id, storeState()); }
    function setHidden(id, hide) { return AppInventory.setHidden(id, hide); }

    function updateApps(animateLayout, prepared) { return AppInventory.updateApps(animateLayout, prepared); }

    // The installed-app list: tools/inventory/start.sh (root, started at boot) follows SAM's list and writes it as
    // apps.json into Cat.DATA_DIR; read it here every 10 s (parsed only when it changed).
    property bool watchInventory: onTv
    property int inventoryRead: 0
    property string appsText: ''
    function finishInventoryRead() { return AppInventory.finishInventoryRead(); }
    function readApps() { return AppInventory.readApps(); }

    // ---- Edit mode (hold OK on an icon) ----
    Timer {
        id: editIdle
        interval: 30000
        running: session.editing || session.visualEdit
        onTriggered: {
            if (session.editing) session.finishEditing();
            session.visualEdit = false;
            session.render();
        }
    }
    function touchEditTimer() { if (editing || visualEdit) editIdle.restart(); }
    function startVisualEdit() { return OrganizeApps.startVisualEdit(); }
    function chooseEditApp(index) {
        if (!Cat.movable(apps[index])) return;
        selected = index;
        startEditing();
    }
    function placeEditApp(index) { return OrganizeApps.placeEditApp(index); }
    function moveGrabbedApp(index) { return OrganizeApps.moveGrabbedApp(index); }
    function startEditing() { return OrganizeApps.startEditing(); }
    function finishEditing() { return OrganizeApps.finishEditing(); }
    function editKey(key, back) { return OrganizeApps.editKey(key, back); }

    // ---- Settings ----
    // No persistent Loader, frame connection or timer when analytics is off.
    property var observer: null
    property string analyticsMode: 'off'
    function startAnalytics() {
        var component = Qt.createComponent("Analytics.qml");
        if (component.status === Component.Ready)
            observer = component.createObject(session, {full: analyticsMode === 'full'});
        else console.warn(component.errorString());
    }
    function setAnalytics(mode) {
        if (mode === analyticsMode || ['full','limited','off'].indexOf(mode) < 0) return;
        if (mode === 'off') {
            maintenancePages.ask(Ui.text("Turn Off Analytics?"),
                Ui.text("This also deletes all tvOS Suite diagnostic data stored on this TV."),
                Ui.text("Turn Off"),true,function(){ session.applyAnalytics('off'); });
            return;
        }
        if (analyticsMode !== "off") {
            maintenancePages.ask(Ui.text("Change Analytics Settings?"),
                Ui.text("All analytics data stored on this TV will be deleted."),
                Ui.text("Change Settings"),true,function(){ session.applyAnalytics(mode); });
            return;
        }
        applyAnalytics(mode);
    }
    property var analyticsLogs: null
    property bool managingAnalytics: false
    function manageAnalytics(request, complete) {
        if (managingAnalytics) return;
        managingAnalytics = true;
        function done(reply) {
            managingAnalytics = false;
            if (reply && (reply.epoch || reply.files)) complete(reply);
            else {
                analyticsLogs = null;
                if (request.action !== "list" || currentSettingsPage === "analyticsLogs")
                    confirmDialog.alert(Ui.text("Analytics"),Ui.text("Try again later."));
            }
            if (settings.open) refreshSettings();
        }
        if (typeof previewHost !== "undefined") {
            function received(reply) {
                previewHost.analyticsReply.disconnect(received);
                done(reply);
            }
            previewHost.analyticsReply.connect(received);
            previewHost.diagnostics(JSON.stringify(request));
        } else if (companion.address) companion.request("/ui/diagnostics",request,done);
        else done(null);
    }
    function applyAnalytics(mode) {
        manageAnalytics({action:"mode", mode:mode}, function(reply) {
            Store.analyticsChanged(mode, reply.epoch);
            if (observer) {
                observer.stop();
                observer.destroy();
                observer = null;
            }
            analyticsLogs = {files:[], directory:reply.directory};
            analyticsMode = mode;
            if (mode !== 'off') startAnalytics();
        });
    }
    function askDeleteLog(file) {
        var all = file === "";
        maintenancePages.ask(all ? Ui.text("Delete All Analytics Data?") : Ui.text("Delete Analytics Log?"),
            all ? Ui.text("All analytics data stored on this TV will be deleted.") : Ui.text("“%1” will be deleted from this TV.", file),
            Ui.text("Delete"),true,function() {
                manageAnalytics(all ? {action:"clear"} : {action:"delete", file:file}, function(reply) {
                    if (reply.epoch) {
                        Store.analyticsChanged(analyticsMode, reply.epoch);
                        if (observer) {
                            observer.queue = [];
                            observer.epoch = reply.epoch;
                        }
                    }
                    analyticsLogs = reply;
                });
            });
    }
    function setPref(name, value) {
        if (prefs[name] === value) return true;
        if (!prefs.save(name, value)) {
            preferenceFailed();
            return false;
        }
        prefs[name] = value;
        return true;
    }
    function preferenceFailed() {
        var dialog = profileSheet.item ? profileSheet.item.sheetDialog : confirmDialog;
        dialog.alert(Ui.text("Settings"), Ui.text("The setting could not be saved."));
    }
    function onOff(on) { return Ui.text(on ? 'On' : 'Off'); }

    function reorderFolderMember(folderId, memberId, targetId) { return OrganizeApps.reorderFolderMember(folderId, memberId, targetId); }
    property var pendingMove: null
    property var arrivingMove: null
    // Retain the old delegates until their exit finishes, then arrange the latest inventory.
    property var profileDepartures: null
    Timer {
        id: profileExit
        property var prepared: null
        interval: FocusMotion.tileExitMs
        onTriggered: {
            session.updateApps(true, prepared);
            prepared = null;
        }
    }
    Timer { id: moveExit; interval: FocusMotion.tileExitMs; onTriggered: session.finishFolderMove() }
    Timer {
        id: layoutSettle
        property bool profileChange: false
        interval: 360
        onTriggered: { profileChange = false; session.arrivingMove = null; }
    }
    function moveToFolder(app, target) { return OrganizeApps.moveToFolder(app, target); }
    function finishFolderMove() { return OrganizeApps.finishFolderMove(); }
    function renameFolder(folder) { return OrganizeApps.renameFolder(folder); }

    property var runningIds: []
    function refreshRunning() { return HomeSettingsActions.refreshRunning(); }
    property var previewAdapter: null
    property bool fetchingPack: false
    property bool packFailed: false
    function updateIconResources() { return HomeSettingsActions.updateIconResources(); }
    KodiPlayback {
        id: kodiPlayback
        statusFile: Cat.dataUrl('kodi-play.status')
        onRequested: LaunchActions.startTarget('org.xbmc.kodi', Ui.appName(session.appById['org.xbmc.kodi']) || 'Kodi', function (done) {
            session.call('luna://com.webos.settingsservice/setSystemSettings',
                      {app_id:Cat.OWN_ID, category:'tvos-suite', settings:{kodiPlay:token}}, function (r) {
                if (kodiPlayback.requestId !== token) { done({returnValue:false}); return; }
                if (!r || !r.returnValue) { kodiPlayback.requestId = ''; done(r); return; }
                session.requestAppLaunch({id:'org.xbmc.kodi', launchPointId:'org.xbmc.kodi_default'}, function (reply) {
                    if ((!reply || !reply.returnValue) && kodiPlayback.requestId === token) kodiPlayback.requestId = '';
                    done(reply);
                });
            });
        })
        onFailed: confirmDialog.alert(Ui.text('Unable to Play “%1”', title), Ui.text('Playback couldn’t start in “Kodi”.'))
    }
    IconRefreshController {
        id: iconRefresh
        statusFile: Cat.dataUrl('refetch.status')
        monitorWorker: session.watchInventory
        onBusyChanged: if (settings.open) session.refreshSettings()
        onRequested: {
            ++session.iconResourceRevision;
            session.readIconPack(function (ok) {
                if (requestId !== token) return;
                if (!ok) { finish(token, 'failed'); return; }
                if (!monitorWorker) {
                    if (session.previewAdapter) session.previewAdapter.refreshIcons(iconRefresh);
                    else finish(token, 'failed');
                    return;
                }
                session.call('luna://com.webos.settingsservice/setSystemSettings',
                          {app_id: Cat.OWN_ID, category: 'tvos-suite', settings: {refetch: token}}, function (r) {
                    if (!r || r.returnValue !== true) finish(token, 'failed', r);
                });
            });
        }
        onCompleted: {
            if (session.packFailed && outcome === 'updated') outcome = 'partial';
            if (outcome === 'updated' || outcome === 'partial') { session.readApps(); session.updateApps(); }
            if (outcome === 'preview' || outcome === 'updated') {
                confirmDialog.alert(Ui.text('Icon Resources Updated'), outcome === 'preview'
                    ? Ui.text('The icons in this preview have been reloaded.') : Ui.text('Your app icons are up to date.'));
            } else {
                var message = outcome === 'timeout' ? Ui.text('The icon update couldn’t be confirmed.')
                    : outcome === 'partial' ? Ui.text('Some icons couldn’t be updated. Try again later.')
                    : session.serviceErrorDetail(result) || Ui.text('Try again later.');
                confirmDialog.alert(Ui.text('Unable to Update Icons'), message);
            }
        }
    }
    function quitApp(app) { return HomeSettingsActions.quitApp(app); }

    QtObject {
        id: settings
        property bool open: false
        property var stack: []
        property bool saverDisabledNotice: false
    }
    function refreshSettings(direction) { return HomeSettingsActions.refreshSettings(direction); }
    readonly property alias deviceStatus: device
    readonly property string currentSettingsPage: settings.open && settings.stack.length ? settings.stack[settings.stack.length-1].page || '' : ''
    property bool selectingAirPlay: false
    property int audioCheck: 0
    function selectAirPlayOutput() { return HomeSettingsActions.selectAirPlayOutput(); }
    onCurrentSettingsPageChanged: {
        saveAdjustment.flush();
        if (currentSettingsPage === "maintenance") maintenancePages.readSharing();
        else maintenancePages.lockSharing();
        ++audioCheck;
        if (legalLoader.item) legalLoader.item.opened = false;
        if (currentSettingsPage === 'analyticsLogs' || (currentSettingsPage === 'privacy' && !analyticsLogs))
            manageAnalytics({action:"list"},function(reply) { analyticsLogs = reply; });
    }
    readonly property bool inAudioPicker: currentSettingsPage==='audioOutput' || currentSettingsPage==='airplaySpeakers'
    onInAudioPickerChanged: if (!inAudioPicker) selectingAirPlay=false
    function refreshOutputPage() {
        if (inAudioPicker) refreshSettings();
    }
    readonly property bool networkPageOpen: settings.open && settings.stack.length>0 &&
                                             settings.stack[settings.stack.length-1].page==='network'
    DeviceStatus {
        id: device
        transport: session.luna
        watchingNetwork: controlCenter.opened || session.networkPageOpen
        previewAudio: !!session.previewReturn
        // The route list isn't visible on the controls tab. Keep the
        // cached outputs and refresh after expansion, or immediately on entry.
        watchingAudio: (controlCenter.opened && (session.centerShade === 1 || audioPickerOpen)) ||
                       session.currentSettingsPage==='av' || session.inAudioPicker
        audioPickerOpen: session.inAudioPicker || (controlCenter.opened && controlCenter.item.page==='audio')
        onOutputsChanged: Qt.callLater(session.refreshOutputPage)
        onActiveOutputChanged: Qt.callLater(session.refreshOutputPage)
        onLocalEnabledChanged: Qt.callLater(session.refreshOutputPage)
        onRemoteOutputsChanged: Qt.callLater(session.refreshOutputPage)
        onConnectingOutputsChanged: Qt.callLater(session.refreshOutputPage)
        onPendingOutputChanged: Qt.callLater(session.refreshOutputPage)
        onReadingAudioChanged: if (!outputs.length) Qt.callLater(session.refreshOutputPage)
        onAudioFailed: {
            controlCenter.dismiss();
            session.reportFailure(Ui.text('Unable to Change Audio Output'),result);
        }
        watchingTimer: controlCenter.opened
        onEndingSoonChanged: passive.sleepReminder(endingSoon)
        onNetworkChanged: Qt.callLater(function(){ if (session.networkPageOpen) session.refreshSettings(); })
        onSaved: if (controlCenter.opened) controlCenter.item.timerSaved(duration)
        onFailed: {
            controlCenter.dismiss();
            session.reportFailure(Ui.text('Unable to Change the Sleep Timer'),result);
        }
    }
    function openSettingsSection(external, section) { return HomeSettingsActions.openSettingsSection(external,section); }
    // Incubate only root rows while Home is idle. No device queries or visit
    // in the switcher until the user actually opens Settings.
    Timer {
        interval: 350
        running: warmup.finished && arrival.finished && !session.away && !settings.open &&
                 !controlCenter.blocking && !recentTasks.visible && !appMotion.drawsCard &&
                 settingsView && !settingsView.currentPanel.pageId && !session.editing
        onTriggered: settingsView.prepareRoot(settingsPages.pageFor('top'))
    }
    Connections {
        target: session.onTv ? session.luna : null
        ignoreUnknownSignals: true
        onEnteredStandby: session.endSettingsTask()
    }
    function endSettingsTask() {
        if (settings.open) closeSettings(true);
        handoff.settingsVisited = false;
        settings.stack = [];
    }
    function openSettings() { openPage('top'); }
    function resumeLauncherSettings() { return HomeSettingsActions.resumeLauncherSettings(); }
    function openPage(id,forceFree) { panelOnly = false; return HomeSettingsActions.openPage(id,forceFree); }
    function closeSettings(instant) { return HomeSettingsActions.closeSettings(instant); }
    function openLegal(document) {
        legalLoader.active = true;
        if (legalLoader.item) {
            legalLoader.item.document = currentSettingsPage === 'privacy' ? 'analytics' : document || 'project';
            legalLoader.item.opened = true;
        }
    }
    function settingsKey(key, back) { if (access.active) return true; return HomeSettingsActions.settingsKey(key, back); }

    // ---- Launch / relaunch ----
    function launchFocus(p) { return LaunchActions.launchFocus(p); }
    function openAt(index) { return LaunchActions.openAt(index); }
    /* SAM and the shell service relaunch tvos-suite with new parameters.
       Home coming back from another app returns to the app you were on; Home pressed while tvos-suite is already in
       front goes to the first app (row 0, column 0). `away`: tvos-suite's window lost focus since the last relaunch
       (an app opened over it); set by the host. */
    readonly property bool lightWall: prefs.appearance === 'Light' ||
                                      ((!prefs.appearance || prefs.appearance === 'Automatic') && daylight)
    property bool away: false
    function relaunch(p) {
        if (access.active) { access.cancel(); return; }
        if (observer && p && p.t) observer.dispatchTime(p.t);
        panelOnly = false;
        return LaunchActions.relaunch(p);
    }

    // ---- Input ----
    function isOk(key) { return key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Select; }
    // LG's remote sends its own Back code (WebOS.Key_webOS_Back, passed in by main.qml) once the window takes Back.
    property var backKeys: []
    function isBack(key) { return key === Qt.Key_Escape || key === Qt.Key_Back || key === Qt.Key_Backspace || backKeys.indexOf(key) >= 0; }

    property double lastMove: 0
    property int heldDirection: 0
    property int directionStep: 0
    readonly property bool fastVerticalHold: directionStep >= 3 && (heldDirection === Qt.Key_Up || heldDirection === Qt.Key_Down)
    property double nextDirectionAt: 0
    // On the home screen, wait for a quiet gap after release so remote repeat pairs cannot turn a hold into a tap.
    // Settings activates its armed row once the same quiet gap confirms the release.
    // One continuous Select gesture may pass through the menu and pick up the same tile.
    property double selectStarted: 0
    Timer {
        id: dragHold
        interval: 32; repeat: true
        property string appId: ''
        function arm(id) { appId = id; restart(); }
        onTriggered: {
            var app = session.contextApp();
            if (!session.menuApp || session.menuApp.id !== appId || !app || app.id !== appId) { stop(); return; }
            if (okGap.running || !appMenu.shown || Date.now() - session.selectStarted < 1500) return;
            stop();
            session.closeMenu();
            if (folderGrid.shown) folderGrid.startEditing(); else session.startEditing();
        }
    }
    property bool okDown: false
    property bool okSuppress: false
    // Overlap the running-app query with a deliberate hold. Short clicks
    // never request a menu. A reply is valid only for the same press and tile.
    property var menuRequest: null
    Timer {
        interval: Math.floor(session.longPressMs * .6)
        running: holdTimer.running
        onTriggered: {
            var app = session.contextApp();
            if (session.okDown && app && !app.gap && !appMenu.visible && !confirmDialog.blocking)
                session.readMenu(app);
        }
    }
    Timer {
        id: holdTimer
        interval: session.longPressMs
        onRunningChanged: {
            if (running) session.menuRequest = null;
            else Qt.callLater(function() {
                if (!holdTimer.running && !session.menuApp) session.menuRequest = null;
            });
        }
        onTriggered: {
            if (!session.okDown || confirmDialog.active) return;
            session.okDown = false;
            session.okSuppress = true;
            session.openAppMenu(true);
            if (session.menuApp) dragHold.arm(session.menuApp.id);
            session.pressTarget = '';
        }
    }
    Timer {
        id: okGap
        interval: 70
        onTriggered: {
            holdTimer.stop(); dragHold.stop();
            // A service reply can open a modal between key-down and this delayed key-up.
            if (confirmDialog.active) {
                session.okDown = false; session.okSuppress = false; session.pressTarget = '';
                if (settings.open) settingsView.releaseRow();
                return;
            }
            if (session.okSuppress) {
                session.okSuppress = false;
                if (settings.open && settingsView.releaseRow()) session.settingsKey(Qt.Key_Return, false);
                return;
            }
            if (session.okDown) { session.okDown = false; session.pressTarget = ''; if (folderGrid.shown) folderGrid.activate(); else session.press(); }
        }
    }

    function externalCenterKey(key, repeat, released) { return NavigationActions.externalCenterKey(key, repeat, released); }
    property string companionAddress
    property Item companionModalSurface
    readonly property bool companionPairingActive: homePairing.visible
    property string companionCameraId
    readonly property var companionSettings: companion.settings || ({enabled:false, paired:false})
    Timer {
        id: clock
        property string text
        interval: 15000; repeat: true; running: true
        function update() {
            var now = new Date();
            text = session.formatClock(now);
            session.clockTime = now.getTime();
        }
        Component.onCompleted: update()
        onTriggered: update()
    }
    property double clockTime: Date.now()
    // HA publishes the next occurrence of each event, not necessarily on the same day.
    function nextSolarEvent(value, fallbackHour, now) { return HomeSettingsActions.nextSolarEvent(value, fallbackHour, now); }
    readonly property bool daylight: nextSolarEvent(companion.environment.sunset, 19, clockTime) <
                                     nextSolarEvent(companion.environment.sunrise, 7, clockTime)
    readonly property string sceneEnvironment: JSON.stringify({
        daylight: daylight, south: companion.environment.hemisphere === 'south',
        weather: typeof companion.environment.weather === 'string' ? companion.environment.weather : ''
    })
    readonly property bool companionSettingsReady: !!companion.settings
    onCompanionSettingsChanged: if (!companionSettings.paired && cameraSession) cameraSession.clear()
    property bool companionSaving: false
    property bool privacySaving: false
    readonly property bool privacyEnabled: previewAdapter ? previewAdapter.privacy : !!companionSettings.privacyEnabled
    function togglePrivacy() { return HomeSettingsActions.togglePrivacy(); }
    readonly property var companionCameras: companionEntities(true)
    readonly property var viewerCameras: companionCameras.concat(previewAdapter ? previewAdapter.cameras : []).slice(0,9)
    readonly property Item cameraBackground: underlying
    function cameraFocusSound(x) { return HomeSettingsActions.cameraFocusSound(x); }
    readonly property var companionScenes: companionEntities(false)
    readonly property bool companionHomeAvailable: viewerCameras.length + companionScenes.length > 0
    onCompanionHomeAvailableChanged: if (!companionHomeAvailable) cameraPinned = false
    readonly property var companionCamera: viewerCameras.filter(function(camera) {
        return camera.id === session.companionCameraId;
    })[0] || viewerCameras[0] || null
    readonly property bool hasHomeCamera: !!companionCamera
    readonly property alias cameraSnapshots: cameraSession.cameraSnapshots
    readonly property alias cameraSnapshot: cameraSession.cameraSnapshot
    readonly property var cameraStream: companionCamera ? companionCamera.stream : companion.catalog || !previewAdapter ? "" : previewAdapter.cameraStream

    function companionEntities(camera) { return HomeControls.companionEntities(camera); }
    function updateCompanionEntity(id, key, value) { return HomeControls.updateCompanionEntity(id, key, value); }
    function refreshCompanionSettings() { return HomeControls.refreshCompanionSettings(); }
    function finishCompanionChange(success, error) { return HomeControls.finishCompanionChange(success, error); }
    function toggleCompanion() { return HomeControls.toggleCompanion(); }
    function askUnpairCompanion() { return HomeControls.askUnpairCompanion(); }
    function cycleCompanionCamera(direction) { return HomeControls.cycleCompanionCamera(direction); }

    CompanionClient {
        id: companion
        onSoftwareChanged: maintenancePages.software.receive(software)
        visibleNotice: passive.noticeId
        noticeMode: passive.sleepVisible ? "sleep" : passive.expanded ? "full" : passive.canExpand ? "door" : "text"
        address: session.companionAddress
        onDoorbell: session.ringDoorbell(event, true)
        onDoorbellRenew: if (!session.watchingDoorbell(event.cameraId)) passive.renewDoorbell(event)
        onNotification: passive.presentCompanion(event)
        onSettingsChanged: Qt.callLater(session.refreshCompanionSettings)
        onCatalogChanged: Qt.callLater(session.refreshCompanionSettings)
    }
    CompanionPairing {
        id: homePairing
        lightAppearance: session.lightWall
        parent: session.companionModalSurface || session
        anchors.fill: parent
        z: 150
        scene: session.away ? null : underlying
        returnFocus: parent === session ? session : session.externalCenter ? session.shellWindow.controls : null
        challenge: companion.pairing
        isBack: function(key) { return session.isBack(key); }
        onCancelled: companion.cancel()
    }
    property url cameraPlayer: Qt.resolvedUrl("../camera/CameraPlayer.qml")
    property string cameraName: companionCamera ? companionCamera.title : Ui.text("Front Door")
    readonly property url cameraImage: companionCamera ? cameraSnapshot.url || "" : companion.catalog || !previewAdapter ? "" : previewAdapter.cameraImage
    readonly property bool controlCenterOpen: controlCenter.opened
    readonly property bool inputSuspended: controlCenter.requested && !externalCenter
    function pinDoorbell(id, still) { return HomeControls.pinDoorbell(id, still); }
    function toggleCameraAccessory(device, id) { return HomeControls.toggleCameraAccessory(device, id); }
    property bool cameraPinned: false
    property string pinnedId: ""
    property bool pinControlsActive: false
    property int pinCorner: 0
    property rect pinReturnOrigin
    property var pinnedStill: null
    onCameraPinnedChanged: if (cameraPinned) {
        pinnedId=companionCamera ? companionCamera.id : "";
    } else {
        pinnedId="";
        pinnedStill=null;
        if (pinControlsActive) dismissPinControls();
    }
    readonly property var homeChooserState: previewAdapter ? previewAdapter.homeChooser : capabilities.homeChooser
    readonly property bool homeChooserInstalled: homeChooserState === true
    readonly property var homeSelection: homeChooserInstalled ? false :
        previewReturn || !onTv ? maintenancePages.demoHome :
        luna && luna.selectedHome ? luna.selectedHome === appId :
        maintenancePages.device.defaultHome !== undefined ? maintenancePages.device.defaultHome :
        companionSettings.systemHome === undefined ? null : !companionSettings.systemHome
    readonly property var capabilities: companionSettings.capabilities || ({})
    function supports(feature) {
        return !onTv || previewReturn || capabilities[feature] !== false;
    }
    readonly property bool remoteAvailable: homeSelection === true && supports("remote")
    // A cold launch can deliver the requested overlay before the system replies.
    property var pendingRemoteLaunch: null
    onHomeSelectionChanged: if (pendingRemoteLaunch) Qt.callLater(dispatchRemoteLaunch)
    function dispatchRemoteLaunch() {
        if (homeSelection === null || !pendingRemoteLaunch) return;
        // Hold the preloader until the intended surface has taken ownership.
        var request = pendingRemoteLaunch;
        relaunch(request);
        pendingRemoteLaunch = null;
    }
    function requireDefaultHome() { return NavigationActions.requireDefaultHome(); }
    onRemoteAvailableChanged: {
        if (currentSettingsPage === "remote" || currentSettingsPage === "remote-buttons" || currentSettingsPage === "maintenance") refreshSettings();
    }
    readonly property bool cameraPiPEnabled: remoteAvailable && buttonMap.remoteButton("home").enabled
    readonly property bool nativeCameraControls: onTv && !previewReturn && !!shellWindow
    onCameraPiPEnabledChanged: if (!cameraPiPEnabled && cameraPinned) closeCameraPin()
    property Item floatingHudHost: null
    readonly property bool floatingHudVisible: passive.needsFloatingWindow
    function updateVolume(value,muted) { passive.updateVolume(value, muted); }
    readonly property bool centerCameraExpanded: !!controlCenter.item && controlCenter.item.cameraExpanded
    readonly property string cameraRemoteMode: cameraPinned && !controlCenter.opened ? "pip" :
        controlCenter.opened && centerCameraExpanded ? "camera" : ""
    onCameraRemoteModeChanged: if (nativeCameraControls) Store.set("cameraRemoteMode",cameraRemoteMode)
    property var cameraRecentsRequest: null
    onCenterCameraExpandedChanged: if (!centerCameraExpanded && cameraRecentsRequest) {
        var request=cameraRecentsRequest;
        cameraRecentsRequest=null;
        if (request.external && nativeCameraControls) {
            controlCenter.dismiss();
            call('luna://com.webos.applicationManager/launch',
                 {id:appId,params:{activateType:'cameraRecents',origin:request.origin,t:Date.now()}});
        } else presentCameraRecents(request.origin);
    }
    readonly property real centerShade: controlCenter.item ? controlCenter.item.cover : 0
    property rect centerAvatarOrigin: Qt.rect(0,0,0,0)
    function prepareExternalCenter() { controlCenter.prepare(); }
    function discardPreparedCenter() {
        controlCenter.discard();
        pinReturnOrigin=Qt.rect(0,0,0,0);
    }
    function showExternalCenter() {
        if (homeSelection === true) controlCenter.open();
        else shellWindow.hide();
    }
    function toggleControlCenter() { return NavigationActions.toggleControlCenter(); }
    property alias previewTasks: handoff.previewTasks
    AppHandoff { id: handoff; home: session; transition: appMotion; switcher: recentTasks.item }
    readonly property alias remote: buttonMap
    RemoteInput {
        id: buttonMap
        onChanged: session.refreshSettings()
        onSaveFailed: session.preferenceFailed()
        onGesture: session.previewGesture(button, kind)
    }
    function previewGesture(button,gesture) { return NavigationActions.previewGesture(button,gesture); }
    function homeDown(button) { if (access.active) return; return NavigationActions.homeDown(button); }
    function homeUp() { buttonMap.homeUp(); }
    function cancelHomeGesture() { buttonMap.cancelHomeGesture(); }
    function singleHome() { return NavigationActions.singleHome(); }
    function dismissCenterForTasks() { return NavigationActions.dismissCenterForTasks(); }
    function collapseCenterCamera() { return NavigationActions.collapseCenterCamera(); }
    function dispatchCameraRemote(kind,origin) { return NavigationActions.dispatchCameraRemote(kind,origin); }
    function openRecentTasks(origin) {
        panelOnly = false;
        return NavigationActions.openRecentTasks(origin);
    }
    function presentCameraRecents(origin) { return NavigationActions.presentCameraRecents(origin); }
    function recentCoverReleased() { handoff.recentCoverReleased(); }
    Loader {
        id: recentTasks; parent: homeStage; anchors.fill: parent; z:95
        asynchronous: true
        active: session.preload || !asynchronous
        source: "RecentTasks.qml"
        function ensure() {
            if (session.observer) session.observer.use("tasksLoad",!!item);
            if (!item) asynchronous = false;
            return !!item;
        }
        scale: saver.origin === 'surface' ? saver.backdropZoom : 1
        visible: !!item && item.tasks.length>0
        readonly property bool showingSettings: !!item && item.showingSettings
        readonly property bool exiting: !!item && item.exiting
        readonly property var destination: item ? item.destination : null
        function key(code,back,ok,repeat) { if (item) item.key(code,back,ok,repeat); }
        function back() { if (item) item.back(); }
        onLoaded: {
            item.homeId=Qt.binding(function(){return session.appId;});
            item.homeScene=Qt.binding(function(){return underlying.menuLayer;});
            item.coversHome=true;
            item.settingsScene=Qt.binding(function(){return settingsView;});
            item.ground=Qt.binding(function(){return backdrop ? backdrop.appearanceGround : [item.groundTint, item.groundTint];});
            item.lightAppearance=Qt.binding(function(){return session.lightWall;});
        }
        Connections {
            target:recentTasks.item
            onDismissRequested: handoff.dismissTask(entry)
            onResumeRequested: {
                var target=entry;
                session.access.guardApp(target.id,function(){
                    var current = recentTasks.visible && recentTasks.item && recentTasks.item.tasks[recentTasks.item.selected];
                    if (current && current.id===target.id) handoff.resumeTask(target);
                });
            }
            onExpansionFinished: handoff.finishTaskExpansion(entry)
        }
    }
    readonly property bool doorbellExpanded: passive.expanded
    InputRouter {
        id: inputRouter
        host: session
        notices: passive
        screenSaver: saver
        center: controlCenter
        tasks: recentTasks
        transition: handoff
        motion: appMotion
        chooser: aerialChooser
        dialog: confirmDialog
        backDelay: backSaverDelay
    }
    function cancelTransitionPress() {
        holdTimer.stop(); okGap.stop(); okDown = false; okSuppress = false;
    }
    function noticeKey(id, key, repeat) { return inputRouter.noticeKey(id, key, repeat); }
    function profileOwnsKey(key) {
        return profileSheet.item && !controlCenter.blocking && key !== Qt.Key_F2 && key !== Qt.Key_Home &&
               !(previewReturn && key === Qt.Key_Backslash);
    }
    function centerPress(key, repeat) {
        if (access.active) return !access.item || access.item.key(key,repeat,false);
        if (profileOwnsKey(key)) return profileSheet.item.key(key,repeat,false);
        var timed=observer && !repeat && !nameDialog.visible && !settings.open && !away &&
                  (key===Qt.Key_Up || key===Qt.Key_Down || key===Qt.Key_Left || key===Qt.Key_Right);
        var at=timed ? Date.now() : 0;
        var handled=inputRouter.centerPress(key, repeat);
        if (at && handled && observer) observer.input(at);
        return handled;
    }
    function centerRelease(key, repeat) { if (access.active) return !access.item || access.item.key(key,repeat,true); if (profileOwnsKey(key)) return profileSheet.item.key(key,repeat,true); return inputRouter.centerRelease(key, repeat); }
    Keys.onPressed: event.accepted = operationLocked || centerPress(event.key,event.isAutoRepeat) || nameDialog.visible || keyDown(event.key,event.isAutoRepeat)
    Keys.onReleased: event.accepted = operationLocked || centerRelease(event.key,event.isAutoRepeat) || nameDialog.visible || keyUp(event.key,event.isAutoRepeat)

    function keyDown(key, repeat) { return NavigationActions.keyDown(key, repeat); }
    function keyUp(key, repeat) { return NavigationActions.keyUp(key, repeat); }

    // ---- App menu (hold OK on an app): Quit App (if running), Edit Home Screen, Delete App ----
    property var menuApp: null
    property bool restoringMenuFocus: false
    Timer {
        id: menuFocusDelay
        interval: 650
        onTriggered: session.restoringMenuFocus = false
    }
    function deletable(app) { return OrganizeApps.deletable(app); }
    function contextApp() { return folderGrid.shown ? folderGrid.members[folderGrid.selected] : apps[selected]; }
    function openAppMenu(fromHold) { return OrganizeApps.openAppMenu(fromHold); }
    function readMenu(app) { return OrganizeApps.readMenu(app); }
    function showMenu(rows) { return OrganizeApps.showMenu(rows); }
    function closeMenu(restoreFocus) { return OrganizeApps.closeMenu(restoreFocus); }
    function menuKey(key, back) { return OrganizeApps.menuKey(key, back); }
    function menuActivate() { return OrganizeApps.menuActivate(); }
    function askDelete(app, afterMenu) { return OrganizeApps.askDelete(app, afterMenu); }
    property var removalRequests: ({})
    property var fadingRemovals: ({})
    property var pendingInventory: null

    function deleteApp(app) { return OrganizeApps.deleteApp(app); }
    // An installer acknowledgement is not an inventory change. Animate only confirmed removals.
    function receiveInventory(map) { return AppInventory.receiveInventory(map); }
    Timer {
        id: removalFinish; interval: FocusMotion.tileExitMs
        onTriggered: {
            Object.keys(session.fadingRemovals).forEach(function (id) { delete session.removalRequests[id]; });
            session.installed = session.pendingInventory;
            session.pendingInventory = null;
            if (session.pendingMove) session.finishFolderMove(); else session.updateApps(true);
            session.fadingRemovals = {};
        }
    }
    Timer {
        id: appsRefresh; interval: 850; repeat: true
        onTriggered: {
            var requests = session.removalRequests;
            Object.keys(requests).forEach(function (id) {
                if (Date.now() >= requests[id].deadline && !session.fadingRemovals[id]) {
                    confirmDialog.alert(Ui.text('Unable to Confirm Removal of “%1”', requests[id].name),
                                        Ui.text('The TV hasn’t confirmed that the app was deleted.'));
                    delete requests[id];
                }
            });
            if (Object.keys(requests).length) session.readApps();
            else stop();
        }
    }

    // Freeze automatic changes to a hidden Home. A return transition must
    // land on the same poster it left, even after a long application session.
    readonly property bool shelfVisible: arrival.finished && !pickerPending && !pickerOpen &&
                                         !away && !settings.open && !saver.playing &&
                                         !recentTasks.visible && !appMotion.drawsCard
    onShelfVisibleChanged: {
        if (!shelfVisible) carouselTimer.stop();
        else if (sessionReady && surface) scheduleCarousel();
    }
    // ---- Timers ----
    Timer { id: revealTimer; interval: 0; property int index: -1; onTriggered: session.reveal(index) }
    Timer {
        interval: session.carouselMs; repeat: true
        running: session.shelfVisible && session.mode === 'home' && !session.editing && !session.returningToDock &&
                 session.selected === session.shelfApp && session.style === 'row' &&
                 !!session.shownScene && session.shownScene.item && session.shownScene.item.shape === 'inset' &&
                 session.itemsOf(session.shelfApp).length > 1
        onTriggered: {
            session.card = (session.card + 1) % session.itemsOf(session.shelfApp).length;
            session.render();
        }
    }
    Timer {
        id: carouselTimer
        property string heldPage: ''
        property double deadline: 0
        onTriggered: {
            if (session.backdrop && session.backdrop.front.playingPreview) {
                interval = 100;
                restart();
                return;
            }
            var remaining = deadline - Date.now();
            if (remaining > 0 && remaining <= session.carouselMs) {
                interval = Math.min(500, remaining);
                restart();
            } else session.turnPage(1, true);
        }
    }
    Timer {
        id: dockDwell
        interval: 16; repeat: true
        property double seatedAt: 0
        running: session.returningToDock && session.dockSeated && session.mode === 'home'
        onRunningChanged: if (running) seatedAt = Date.now()
        onTriggered: {
            var elapsed = Date.now() - seatedAt;
            if (elapsed >= 0 && elapsed < 380) return;
            session.returningToDock = false;
            if (session.shelfApp !== session.selected) {
                session.commitShelf();
            } else { session.showReadyPicture(session.selected); session.render(); }
        }
    }
    Timer {
        id: shelfTimer
        interval: session.shelfDwellMs
        onTriggered: session.commitShelf()
    }
    function settingsOpenNow() { return settings.open; }

    // LG Magic Remote: the scroll wheel moves one row per notch (throttled).
    MouseArea {
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.NoButton
        property double at: 0
        onWheel: {
            backSaverDelay.stop();
            session.touchEditTimer();
            if (Date.now() - at < 280 || !wheel.angleDelta.y || session.editing || session.restoringMenuFocus) return;
            at = Date.now();
            var down = wheel.angleDelta.y < 0;
            if (settings.open) { session.settingsKey(down ? Qt.Key_Down : Qt.Key_Up, false); return; }
            if (session.visualEdit) { session.move(0, down ? 1 : -1); return; }
            if (session.mode === 'shelf') { if (down) session.shelfKey(Qt.Key_Down, false); return; }
            session.gridKey(down ? Qt.Key_Down : Qt.Key_Up);
        }
    }

    // ---- Settings ----
    function previewUpdateRestart() { return HomeControls.previewUpdateRestart(); }
    Item {
        anchors.fill: parent
        z: 10000
        visible: session.operationLocked
        onVisibleChanged: if (visible) { session.cancelTransitionPress(); session.cancelHomeGesture(); }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel.accepted = true }
        Rectangle { anchors.fill:parent; color:'black'; visible:maintenancePages.covered }
        Loader {
            id: maintenanceSpinner
            active: maintenancePages.covered
            onActiveChanged: visible = true
            anchors.centerIn: parent
            // Restore System Home keeps this card until the system takes over.
            // Leave a black frame behind the outgoing spinner, without a logo.
            Timer {
                running: maintenancePages.covered && maintenancePages.job === "restore"
                interval: 2000
                onTriggered: maintenanceSpinner.visible = false
            }
            sourceComponent: ActivitySpinner { width: 52; height: 52 }
        }
        Loader {
            id: updateStartup
            anchors.fill: parent
            active: false
            sourceComponent: UpdateStartup {
                coverProbe: session.launchParams && session.launchParams.coverProbe || ""
                prepared: session.arrivalReady
                onFinished: updateStartup.active = false
            }
        }
    }
    MaintenanceCatalog {
        id: maintenancePages
        host: session
        dialog: confirmDialog
    }
    readonly property var settingsPages: settingsView ? settingsView.catalog : null
    readonly property Item settingsView: settingsHost.item
    readonly property Item aerialChooser: settingsView ? settingsView.chooser : null
    ConfirmDialog {
        id: confirmDialog
        deferNotices: session.operationLocked || session.access.active
        parent: underlying
        z: 3
        lightAppearance: session.lightWall
        onActiveChanged: if (!active && !notices.length && !settings.open) {
            session.restoringMenuFocus = true;
            menuFocusDelay.restart();
        }
        sceneSource: aerialChooser && aerialChooser.opened ? aerialChooser : settings.open ? settingsView : underlying.menuLayer
        anchors.fill: parent
    }

    RenameDialog {
        id: nameDialog
        launcher: session
        parent: underlying; z: 4
        lightAppearance: session.lightWall
        anchors.fill: parent
        backKeys: session.backKeys
        backgroundItem: settings.open ? settingsView : folderGrid.blocking ? underlying.folderSurface : underlying.gridLayer
        onClosed: session.forceActiveFocus()
    }

    ControlCenterHost {
        id: controlCenter
        z: !external && session.pickerOpen ? homeStage.z + 1 : 100
        finishDuringStartup: warmup.active && arrival.waiting &&
                             (warmup.holding ? warmup.framePresented : arrival.prepared)
        localSurface: session
        away: session.away && !session.coveredStartup
        externalWindow: session.shellWindow
        onOpenedChanged: {
            if (opened) profileNotice.pending=false;
            if (opened && session.pinReturnOrigin.width > 0) Qt.callLater(session.finishPinReturn);
            else if (opened) session.companionCameraId="";
            else if (session.cameraPinned) session.companionCameraId=session.pinnedId;
        }
        onStandbySelected: session.requestStandby()
        onDestinationSelected: session.openCenterDestination(destination, fromExternal)
        source: Qt.resolvedUrl("LauncherCenter.qml")
        onUnavailable: {
            session.pinReturnOrigin=Qt.rect(0,0,0,0);
            if (session.externalCenter) session.shellWindow.hide();
            else session.forceActiveFocus();
        }
    }

    CameraSession {
        id: cameraSession
        host: session
        client: companion
        center: controlCenter.item
        parent: session.cameraPinned || session.externalCenter ? passive.hudSurface : session
    }
    readonly property alias cameraFeedLoader: cameraSession.cameraFeedLoader
    function cameraFeedAt(index) { return cameraSession.cameraFeedAt(index); }
    Rectangle {
        parent: passive.hudSurface
        anchors.fill: parent; z: 100; color: "#50000000"
        opacity: session.pinControlsActive ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration:140 } }
    }
    readonly property Item pinnedCamera: cameraPin.item
    Loader {
        id: cameraPin
        active: session.cameraPinned
        source: "PinnedCamera.qml"
    }
    function activatePinControls() { return HomeControls.activatePinControls(); }
    function dismissPinControls() { return HomeControls.dismissPinControls(); }
    function closeCameraPin() { return HomeControls.closeCameraPin(); }
    function openPinnedCamera() { return HomeControls.openPinnedCamera(); }
    function finishPinReturn() { return HomeControls.finishPinReturn(); }

    property string volumeRoute: ""
    readonly property bool volumeVisible: passive.volumeVisible
    function displayVolume(value,delta,receiver,muted,pending) { passive.displayVolume(value,delta,receiver,muted,pending); }

    readonly property var profiles: Profiles.list(prefs)
    Binding { target: Accessibility; property: "preferences"; value: session.prefs.accessibility || null }
    // Slider feedback is live. Commit the last detent on idle or before leaving.
    Timer {
        id: saveAdjustment
        interval: 320
        onTriggered: commit()
        function commit() {
            if (session.prefs.save("accessibility", session.prefs.accessibility)) return;
            session.prefs.accessibility = Store.get("prefs", {}).accessibility || null;
            session.preferenceFailed();
        }
        function flush() {
            if (!running) return;
            stop();
            commit();
        }
    }
    Component.onDestruction: saveAdjustment.flush()
    function setAccessibility(key, value, adjusting) {
        var next = Object.assign({}, prefs.accessibility || {});
        next[key] = value;
        if (adjusting) {
            prefs.accessibility = next;
            saveAdjustment.restart();
            return;
        }
        saveAdjustment.stop();
        setPref("accessibility", next);
    }
    readonly property int activeProfile: profiles[prefs.activeProfile] ? prefs.activeProfile : 0
    readonly property var currentProfile: profiles[activeProfile] || null
    readonly property string initial: currentProfile ? Profiles.initials(currentProfile.name) : ""
    function saveProfile(index,name,image) { return ProfileActions.save(index,name,image); }
    readonly property real arrivalMs: arrival.elapsedMs
    readonly property bool arrivalWaiting: arrival.waiting
    readonly property bool choosingProfile: pickerOpen && !profileSheet.item.releasing
    readonly property bool pickerOpen: !!profileSheet.item && profileSheet.item.fromPicker
    function switchProfile(index, announce) {
        var changed=index!==activeProfile;
        ProfileActions.select(index);
        if (changed && activeProfile===index) HomeSettingsActions.leaveRestrictions();
        var switched=!!announce && changed && activeProfile===index;
        profileNotice.pending=switched;
    }
    Timer {
        id:profileNotice
        property bool pending:false
        running:pending && arrival.finished && !session.pickerOpen
        interval:260
        onTriggered:{
            pending=false;
            session.announceProfile();
        }
    }
    function announceProfile() {
        if (controlCenter.opened || session.noticeOwnsSlot || !session.currentProfile || settings.open) return;
        var key=buttonMap.remoteButton("home");
        passive.presentNotice("profile",session.currentProfile.name,
            {person:session.currentProfile,hint:(!!session.previewReturn || !session.onTv || session.remoteAvailable && key.enabled && key.long==="center")});
    }
    function askDeleteProfile(index) { access.guard("profiles",function(){ProfileActions.askDelete(index);}); }
    function showProfiles(picker,index,field) {
        if (!picker) access.guard("profiles",function(){session.presentProfiles(false,index,field);});
        else presentProfiles(true,index,field);
    }
    function presentProfiles(picker,index,field) {
        if (profileSheet.active) return;
        cancelTransitionPress();
        cancelHomeGesture();
        profileSheet.setSource("../profiles/ProfileSheet.qml",{host:session,backdrop:underlying});
        profileSheet.active=true;
        if (profileSheet.item) {
            profileSheet.item.start(picker,index,field,picker && deferHome);
            if (picker && !arrival.waiting) arrival.replay();
        }
    }
    Loader {
        id:profileSheet
        parent:homeStage
        z:5000; anchors.fill:parent
        active:false; focus:active
        onLoaded:{
            item.finished.connect(function(){
                profileSheet.active=false;
                session.forceActiveFocus();
            });
        }
        onStatusChanged:if (status===Loader.Error) active=false
    }
    readonly property bool shouldPick: profiles.length>1 && prefs.showProfilePicker!==false
    // Latch the cold destination before Home creates its delegates. Wake and
    // covered launches already have a prepared Home and keep their own timing.
    property bool pickerFirst: !holdArrival && Profiles.startsWithPicker(launchParams || {}, Store.get("prefs", {}))
    property bool deferHome: pickerFirst
    function preparePickerHome() {
        if (!deferHome) return;
        deferHome=false;
        Qt.callLater(warmup.prime);
    }
    property bool pickerPending:false
    onCoveredStartupChanged: if (!coveredStartup && pickerPending) Qt.callLater(offerProfiles)
    function offerProfiles() {
        if (!pickerPending || away || coveredStartup || (!surface && !deferHome) || settings.open || controlCenter.blocking || recentTasks.visible) return;
        showProfiles(true,-1);
        pickerPending=false;
        if (!pickerOpen) preparePickerHome();
    }
    // Start-up.
    Component.onCompleted: {
        if (nativeCameraControls) Store.set("cameraRemoteMode",cameraRemoteMode);
        var launchKind = (launchParams || {}).activateType;
        var backgroundStart = launchKind === 'shellWarm' || launchKind === 'shellCenter' || launchKind === 'shellSaver';
        if (launchParams && launchParams.afterUpdate === true) updateStartup.active = true;
        // Latch the entry mode. Later launch parameters must never unload a mounted Home.
        panelOnly = !coveredStartup && launchKind === 'shellCenter';
        // A direct switcher request already has its own entrance. Don't
        // animate Home under it or start unrelated loaders on either shortcut.
        var shortcut = !coveredStartup && (launchKind === 'recents' || launchKind === 'shellCenter');

        if (coveredStartup) primeSurfaces = true;
        if (shortcut) warmup.finish();
        else if (!deferHome) Qt.callLater(warmup.prime);
        if (backgroundStart || launchKind === 'recents') arrival.settle();
        else handoff.lastReturnVisit = handoff.frameRecord('foreground').visit || 0;
        prefs.initial = Store.get('prefs', {}) || {};
        access.load();
        pickerPending=!holdArrival && shouldPick &&
                      (!launchKind || launchKind==="home" || backgroundStart);
        pickerFirst = pickerPending && !backgroundStart && !coveredStartup;
        if (!backgroundStart && pickerPending) Qt.callLater(offerProfiles);
        analyticsMode = Store.analyticsMode();
        if (analyticsMode !== 'off') startAnalytics();
        if (surface) surface.initialize();
        var p = launchParams || {};
        if (p.activateType === 'recents' || p.activateType === 'controlCenter') {
            pendingRemoteLaunch = p;
            Qt.callLater(dispatchRemoteLaunch);
        } else if (p.activateType === 'addProfile') Qt.callLater(function(){showProfiles(false,-1);});
        else if (LaunchActions.accessDestination(p.activateType)) Qt.callLater(function(){LaunchActions.openAccess(p.activateType,true);});
        else if (p.activateType === 'settings') openSettings();
        else if (p.activateType === 'network' || p.activateType === 'accessibility') openSettingsSection(true,p.activateType==='network' ? 'network' : 'ax:main');
        sessionReady = true;
        if (Store.get('sleepTimerDeadline',{}).end > Date.now()) Qt.callLater(device.refreshTimer);
    }
}
