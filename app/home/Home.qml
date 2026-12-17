import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/BackdropRegion.js" as Region
import "../design/materials"
import "../design/motion/Curves.js" as Curves
import "../controlcenter"
import "../shell"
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
import "../data/MediaSessions.js" as MediaSessions
import "../data/Locale.js" as Locale
import "../data/Regions.js" as Regions
import "../data/Messages.js" as Messages
import "../data/HomeAppearance.js" as HomeAppearance
import "../shelf/ShelfMotion.js" as Motion
import "../shelf/ShelfScene.js" as ShelfScene
import "../design/focus/FocusMotion.js" as FocusMotion

/* tvos-suite: a Home Screen for LG webOS TVs, inspired by Apple TV, native QtQuick (drawn on the GPU). Runs inside
   main.qml (the TV's WebOSWindow and luna calls) or preview.qml (a desktop window with stubs).
   Geometry: 6 columns of 250x150 icons, 48px gaps, 90px margins, 28px corners, 1.2x focus; Dock glass at
   x 39-1881 / y 784-1012, radius 66; the next row peeks at y 1053. */
Item {
    id: home
    width: 1920
    height: 1080
    focus: true

    // Provided by the host: luna.call(uri, payload, callback(result)) and the launch parameters.
    property var luna: null
    property string appId: 'com.myhades.tvossuite'
    property var launchParams: ({})
    property string version: ''
    property string previewBuild: ''
    // Test only ({"art": "4k"}): decode backdrops at 3840x2160 instead of 1920x1080.
    property bool art4k: false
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
    property var candidates: []
    property var installed: null
    property int rev: 0                 // bumped whenever apps / TMDB items change (bindings read it)
    property int selected: 0
    onSelectedChanged: {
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
    readonly property int shelfCacheHours: [2,24,72,168,720].indexOf(prefs.shelfCacheHours) >= 0 ? prefs.shelfCacheHours : 168
    readonly property var launcherSettingsApp: appById[Cat.SETTINGS_ID] ||
        candidates.filter(function(a){return a.id === Cat.SETTINGS_ID;})[0] || Cat.knownApp(Cat.SETTINGS_ID)
    property var shelfOverrides: ({})
    property url shelfFeedFile: onTv ? Cat.dataUrl('shelf-content.json') : ''
    readonly property var shelfViews: shelfLibrary.views
    function shelfSourceFor(app) {
        return TopShelf.sourceLabel(app,shelfOverrides[app.id],shelfLibrary.feeds[app.id]);
    }
    function shelfImageFailed(item, url) { shelfLibrary.imageFailed(item, url); }
    ShelfLibrary {
        id: shelfLibrary
        retention: home.shelfCacheHours * 3600000
        diskCache: home.onTv && !home.previewReturn
        onCacheRequested: if (home.onTv && !home.previewReturn)
            home.call('luna://com.webos.settingsservice/setSystemSettings',
                      {app_id:home.appId, category:'tvos-suite', settings:{shelfCache:request}}, function(reply) {
                if (!reply || !reply.returnValue) shelfLibrary.lastRequest = '';
            })
        apps: home.apps
        discovery: home.tmdbItems
        overrides: home.shelfOverrides
        feedFile: home.shelfFeedFile
        fetchArtwork: !home.prefs.tmdbOff
        limit: home.localeOptions().posterNumber
        language: home.localeOptions().language
        apiKey: home.prefs.tmdbOff ? '' : home.tmdbKey
        selectedApp: home.apps[home.shelfApp] ? home.apps[home.shelfApp].id : ''
        onViewsChanged: Qt.callLater(home.reconcileShelf)
    }
    function reconcileShelf() {
        var app = apps[shelfApp];
        if (!app) return;
        var items = itemsOf(shelfApp), last = Math.max(0, items.length - 1);
        var old = shownScene && shownScene.appId === app.id && shownScene.item;
        var idx = -1;
        if (old && old.id) {
            for (var i = 0; i < items.length; i++)
                if (items[i].id === old.id && items[i].groupId === old.groupId) { idx = i; break; }
        }
        if (mode === 'shelf' && idx >= 0 && !filmTurning) {
            if (style === 'row') card = idx;
            else page = idx;
        }
        page = Math.min(page,last);
        card = Math.min(card,last);
        if (filmDetails) pill = Math.min(pill, Math.max(0, TopShelf.focusButtons(items[page]).length - 1));
        if (revealedId !== app.id && !revealTimer.running) armReveal();
        render(true);
    }
    property string revealedId: ''
    property bool tmdbAsked: false
    property bool cacheFresh: false
    property var prefs: ({})
    property var shownScene: null
    property bool pointerLive: false
    property bool pointerEnabled: true   // Magic Remote hover (off in scripted previews)
    property double pointerLockUntil: 0
    property Item activeFolder: null
    property string renameAfterMenu: ''
    readonly property QtObject folderGrid: activeFolder || closedFolder
    QtObject { id: closedFolder; property bool shown: false; readonly property bool blocking: false }

    NavigationFeedback {
        id: navigationFeedback
        directory: home.soundDirectory
        clicksEnabled: home.prefs.navigationClicks !== false
        effectsEnabled: home.prefs.soundEffectsAndMusic !== false
        screenSaverAudio: saver.soundEnabled
        foreground: !!home.Window.window && home.Window.window.active
        readonly property bool inFolder: home.folderGrid.shown
        readonly property bool onWall: home.mode === 'shelf' && home.style === 'row'
        focusX: {
            if (controlCenter.opened) return 0.84;
            if (confirmDialog.prepared) return confirmDialog.singleButton || confirmDialog.stacked ? 0.5 : (confirmDialog.choice ? 0.58 : 0.42);
            if (folderMenu.shown) return (folderMenu.x + folderMenu.width / 2) / home.width;
            if (appMenu.shown) return (appMenu.x + appMenu.width / 2) / home.width;
            if (settings.open) return 0.69;
            if (inFolder) {
                var tile = home.folderGrid.tileAt(home.folderGrid.selected);
                return tile ? tile.mapToItem(home, tile.width / 2, 0).x / home.width : 0.5;
            }
            if (home.carouselFull) return 0.15;
            if (onWall) {
                var face = faces.itemAt(shelfFaces.current);
                if (!face || !face.wall || home.card >= face.wallCount || home.card < 0) return 0.5;
                var centerX = face.offsets[home.card] + TopShelf.cardWidth(face.scene.items[home.card].shape) / 2;
                return (home.marginX + centerX - face.scrollOffset) / home.width;
            }
            return (home.selected % home.cols + 0.5) / home.cols;
        }
        route: {
            if (home.renameAfterMenu || (inFolder && home.folderGrid.editNameOnOpen)) return '/folder/input';
            if (controlCenter.opened) return '/control-center';
            var path = inFolder ? '/folder' : home.carouselFull ? '/film/' + home.page + (home.filmDetails ? '/details' : '') : '';
            if (settings.open) path = '/settings/' + settings.stack.map(function (level) { return level.page; }).join('/');
            if (nameDialog.visible) return path + '/input';
            if (confirmDialog.prepared) return path + '/confirm';
            return path;
        }
        menuDepth: controlCenter.opened && controlCenter.item ? controlCenter.item.focusContext : folderMenu.shown ? 2 : appMenu.shown ? 1 : 0
        selection: {
            if (nameDialog.visible) return '';
            if (controlCenter.opened) return controlCenter.item.page + '/' + controlCenter.item.row + (controlCenter.item.audioSlider.focused ? '/volume' : '');
            if (confirmDialog.prepared) return 'button' + confirmDialog.choice;
            if (folderMenu.shown) return 'row' + folderMenu.index;
            if (appMenu.shown) return 'row' + appMenu.index;
            if (settings.open) return 'row' + settingsView.index + (settingsView.currentPanel.audioSlider.focused ? '/volume' : '');
            if (inFolder) return 'member' + home.folderGrid.selected;
            if (home.carouselFull) return 'button' + home.pill;
            if (onWall) return 'poster' + home.card;
            return 'tile' + home.tileFocusStep;
        }
        focusCue: {
            if (nameDialog.visible) return '';
            if (controlCenter.opened || confirmDialog.prepared || appMenu.shown || settings.open || home.carouselFull ||
                (inFolder && home.folderGrid.selected < 0)) return 'focus_change_small';
            return onWall ? 'focus_change_large' : 'focus_change_app_icon';
        }
    }

    readonly property int focusIndex: {
        if (!arrival.focusReady || controlCenter.opened) return -1;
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
    readonly property bool filmTurning: backdrop.turning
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
    Timer {
        id: drawerTravel
        interval: 1; repeat: true
        property real from: 0
        property real to: 0
        property double started: 0
        property real duration: 1
        function retarget(target) {
            from = home.gridProgress;
            to = target;
            started = Date.now();
            duration = Math.max(1, Motion.drawer.duration * Math.abs(to - from));
            if (from === to) stop(); else restart();
        }
        onTriggered: {
            var elapsed = Date.now() - started;
            var fraction = elapsed < 0 ? 1 : elapsed / duration;
            home.gridProgress = fraction >= 1 ? to : from + (to - from) * Curves.progressAt(Motion.drawer, fraction);
            if (fraction >= 1) stop();
        }
    }
    property real scrollDepth: deep
    property real shelfShift: carouselFull ? 440 : 0
    property bool seatingReturnFocus: false
    Behavior on scrollDepth { enabled: !home.seatingReturnFocus; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on shelfShift { enabled: !home.seatingReturnFocus; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    readonly property real dockShift: -723 * gridProgress - scrollDepth + shelfShift
    readonly property real gridShift: -694 * gridProgress - scrollDepth + shelfShift
    readonly property string interactiveShelf: selected === shelfApp && row(selected) === 0 && shownScene &&
        apps[selected] && shownScene.appId === apps[selected].id && shownScene.item && shownScene.style === style ? style : 'none'
    readonly property bool statusShown: (mode === 'home' || (mode === 'shelf' && style === 'row')) &&
        !editing && !menuApp && !restoringMenuFocus && (!settings.open || (appMotion.targeted && appMotion.localCard)) &&
        !folderGrid.blocking && !confirmDialog.active && !controlCenter.opened

    function row(i) { return Math.floor(i / cols); }

    property string tvRegion: 'US'
    property string tvLanguage: Qt.locale().name.replace('_', '-')
    Binding { target: Ui; property: "region"; value: Regions.code(home.prefs.tmdbRegion) || Messages.chineseRegion(home.tvLanguage, home.tvRegion) }
    Binding { target: Ui; property: "language"; value: Messages.resolve(home.prefs.uiLanguage, home.tvLanguage) }
    Connections {
        target: Ui
        onLanguageChanged: {
            clock.update();
            if (settings.open) home.refreshSettings();
        }
    }
    property string tvTimeFormat: 'HH12'
    property string tmdbContext: ''
    property int tmdbRequest: 0
    function regionLabel(code) {
        return code === 'auto' ? Ui.text('Automatic (%1)', Regions.name(Regions.code(tvRegion) || 'US', Ui.language)) : Regions.name(code, Ui.language);
    }
    function localeOptions() { return Locale.options(prefs, tvRegion, tvLanguage); }
    function readTvLocale() {
        if (!onTv) return;
        call('luna://com.webos.settingsservice/getSystemSettings',
             { category: 'option', keys: ['smartServiceCountryCode2', 'country'] }, function (r) {
            var value = r && r.settings;
            if (value) tvRegion = Regions.code(value.smartServiceCountryCode2) || Regions.code(value.country) || tvRegion;
            localeTimer.restart();
        });
        call('luna://com.webos.settingsservice/getSystemSettings', { keys: ['localeInfo'] }, function (r) {
            var info = r && r.settings && r.settings.localeInfo;
            if (info && info.locales && info.locales.UI) tvLanguage = String(info.locales.UI).replace(/_/g, '-');
            localeTimer.restart();
        });
        call('luna://com.webos.service.systemservice/getPreferences', { keys: ['timeFormat'] }, function (r) {
            if (r && (r.timeFormat === 'HH12' || r.timeFormat === 'HH24')) tvTimeFormat = r.timeFormat;
            clock.update();
            if (settings.open) refreshSettings();
        });
    }
    function applyLocale() {
        var context = Locale.context(localeOptions());
        if (context !== tmdbContext) {
            tmdbContext = context;
            tmdbRequest++; // Discard replies still in flight for the previous locale.
            tmdbItems = {};
            tmdbDates = {};
            tmdbAsked = false;
            cacheFresh = loadCache();
            rev++;
            render(true);
            armReveal();
        }
        if (settings.open) refreshSettings();
    }
    Timer { id: localeTimer; interval: 250; onTriggered: home.applyLocale() }
    Timer { interval: 60000; running: home.onTv; repeat: true; onTriggered: home.readTvLocale() }

    function formatClock(date) {
        var hours = date.getHours(), minutes = date.getMinutes();
        var time = (Locale.use12Hour(prefs, tvTimeFormat) ? (hours % 12 || 12) : (hours < 10 ? '0' : '') + hours) +
            ':' + (minutes < 10 ? '0' : '') + minutes;
        if (!Locale.use12Hour(prefs, tvTimeFormat)) return time;
        return Ui.text(hours < 12 ? '%1 AM' : '%1 PM', time);
    }

    // ---- webOS and desktop presentation ----
    property url saverDirectory: Cat.dataUrl('screensaver')
    property var downloadAerial: null
    property var snoopySource: null
    property url snoopyPlayer: Qt.resolvedUrl('../screensaver/SnoopyPlayer.qml')
    property url aerialPlayer: Qt.resolvedUrl('../screensaver/AerialPlayer.qml')
    property var media: ({})
    property bool previewMedia: false
    property int mediaEpoch: 0
    property string rejectedTransport: ""
    property string pendingTransport: ""
    property int transportSerial: 0
    function transportKey(session) {
        return session.id ? JSON.stringify([session.app,session.id,session.playing]) : "";
    }
    function publishSession(session) {
        var key=transportKey(session);
        if (key!==rejectedTransport) rejectedTransport="";
        if (key!==pendingTransport) { pendingTransport=""; transportTimeout.stop(); }
        if (!key || rejectedTransport===key) session.canToggle=false;
        media=session;
    }
    function refreshMedia() {
        if (!luna || previewMedia) return;
        var epoch=++mediaEpoch;
        function stale() { return epoch!==mediaEpoch || previewMedia; }
        call('luna://com.webos.media/getForegroundAppInfo',{},function(reply){
            if (stale()) return;
            var foreground=MediaSessions.current(reply,media.id,appById,appId);
            if (foreground.active && !controlCenter.opened) { publishSession(foreground); return; }
            // Publish a new source immediately. Never show the previous app's art while waiting.
            if (foreground.active && (foreground.app!==media.app || foreground.id!==media.id))
                publishSession(Object.assign({},foreground));
            call('luna://com.webos.media/getActivePipelines',{},function(pipes){
                if (stale()) return;
                var session=foreground.active ? MediaSessions.supplement(foreground,pipes)
                    : MediaSessions.current(pipes,media.id,appById,appId);
                if (!controlCenter.opened || !session.id) { publishSession(session); return; }
                call('luna://com.webos.media/getPipelineState',{mediaId:session.id},function(result){
                    if (!stale()) publishSession(MediaSessions.withTiming(session,result));
                });
            });
        });
    }
    function toggleMediaPlayback() {
        if (!mediaActive || !media.canToggle || !media.id || pendingTransport) return;
        if (previewMedia) {
            var changed=Object.assign({},media);
            if (changed.playing && changed.sampledAt && changed.position>=0 && changed.duration>0)
                changed.position=Math.min(changed.duration,changed.position+Date.now()-changed.sampledAt);
            changed.sampledAt=Date.now(); changed.playing=!changed.playing; media=changed; return;
        }
        var key=transportKey(media), serial=++transportSerial;
        pendingTransport=key;
        transportTimeout.restart();
        call('luna://com.webos.media/'+(media.playing?'pause':'play'),{mediaId:media.id},function(r){
            if (serial!==transportSerial || pendingTransport!==key || key!==transportKey(media)) return;
            if (r && r.returnValue) refreshMedia();
            else rejectTransport();
        });
    }
    function rejectTransport() {
        if (!pendingTransport || pendingTransport!==transportKey(media)) return;
        transportTimeout.stop();
        rejectedTransport=pendingTransport;
        pendingTransport="";
        media=Object.assign({},media,{canToggle:false});
    }
    // A successful service reply can still leave the player unchanged.
    Timer { id: transportTimeout; interval: 4000; onTriggered: home.rejectTransport() }
    Timer { interval:saver.playing && saver.voiced ? 1000 : controlCenter.opened ? 2000 : 5000;triggeredOnStart:true;running:home.onTv && (!home.away || controlCenter.opened || (saver.playing && saver.voiced)) && !home.previewMedia && !!home.luna;repeat:true;onTriggered:home.refreshMedia() }
    readonly property bool mediaActive: !!(media && media.active)
    readonly property alias screenSaver: saver
    property bool nativeSaverActive: false
    property int nativeSaverMinutes: 0
    onNativeSaverActiveChanged: if (nativeSaverActive && saver.playing) saver.finish()
    property int saverWakeKey: 0
    readonly property int firstHomeApp: apps.findIndex(function(app, index) { return index < cols && !app.gap; })
    readonly property bool canArmBackSaver: !away && !settings.open && !controlCenter.blocking &&
        !recentTasks.visible && !folderGrid.blocking && !appMotion.drawsCard && !appMenu.shown &&
        !confirmDialog.blocking && !nameDialog.visible && !editing && !visualEdit &&
        mode === 'home' && firstHomeApp >= 0 && selected === firstHomeApp && !saver.playing
    onCanArmBackSaverChanged: if (!canArmBackSaver) backSaverDelay.stop()
    Timer {
        id: backSaverDelay
        interval: 1000
        onTriggered: if (home.canArmBackSaver) saver.start('', 'home', false)
    }
    function wakeScreenSaver() {
        if (!saver.playing) return false;
        saver.stop();
        return true;
    }
    function askDeleteSnoopyPackage(key) {
        var detail=key==='base' ?
            Ui.text('The “%1” screen saver will be disabled and its downloaded optional data will be deleted.',Ui.text('Snoopy')) :
            Ui.text('You can download this data again.');
        confirmDialog.prepare(Ui.text('Delete “%1”?',saver.snoopyPackageName(key)),detail,
            Ui.text('Delete'), 'destructive', function(){
                if (saver.voiced && saver.playing) saver.stop();
                saver.snoopy.deletePackage(key);
            });
        confirmDialog.present(false);
    }
    function saverMessage(message) { confirmDialog.alert(Ui.text('Screen Saver'), Ui.text(message)); }
    function showSaverDisabledNotice() {
        if (!settings.saverDisabledNotice || settingsView.transitioning) return;
        settings.saverDisabledNotice = false;
        saverMessage('There’s nothing to play. The screen saver won’t start automatically.');
    }
    function setSaverMinutes(minutes) {
        function save() {
            home.setPref('saverMinutes', minutes);
            if (settings.open) home.refreshSettings();
        }
        function compare() {
            if (home.nativeSaverMinutes > 0 && minutes >= home.nativeSaverMinutes) {
                confirmDialog.prepare(Ui.text('Use This Start Time?'),
                    Ui.text('The LG screen saver starts after %1 and may appear first.', Ui.text('%1 Minutes', home.nativeSaverMinutes)),
                    Ui.text('Continue'), 'normal', save);
                confirmDialog.present(false);
            } else save();
        }
        if (!minutes) { save(); return; }
        if (!onTv) { compare(); return; }
        call('luna://com.webos.settingsservice/getSystemSettings', {
            category: 'option', keys: ['screenSaverTimer']
        }, function(reply) {
            var value = reply && reply.returnValue && reply.settings && Number(reply.settings.screenSaverTimer);
            if (reply && reply.returnValue) home.nativeSaverMinutes = value > 0 ? value : 0;
            compare();
        });
    }
    function askDeleteAerial(id) {
        var title = id ? Ui.text('Delete “%1”?', saver.aerials.title(saver.aerials.entry(id))) :
                         Ui.text('Delete All Aerials?');
        var detail = id ? Ui.text('You can download this aerial again.') :
                          Ui.text('Downloaded aerials will be removed from this device.');
        confirmDialog.prepare(title, detail, Ui.text('Delete'), 'destructive',
                              function() { saver.aerials.remove(id); });
        confirmDialog.present(false);
    }
    Connections {
        target: saver.aerials
        onDownloadFailed: confirmDialog.alert(title ? Ui.text('Unable to Download “%1”',title) : Ui.text('Unable to Download Aerial'),
                                             Ui.text('Check the network connection and available storage, then try again.'))
        onRemovalFailed: confirmDialog.alert(id === 'all' ? Ui.text('Unable to Delete Aerials') :
                                            Ui.text('Unable to Delete “%1”',saver.aerials.title(saver.aerials.entry(id))),
                                            Ui.text('Try again later.'))
    }
    function tryScreenSaver(mode, mediaPlaying) {
        if (nativeSaverActive || saver.playing || controlCenter.blocking || confirmDialog.blocking || nameDialog.visible) return false;
        var error = mode && saver.missingContent(mode);
        if (error) { saverMessage(error); return false; }
        var origin = away ? 'external' : settings.open ? 'settings' :
                     recentTasks.visible || folderGrid.blocking || mode === 'shelf' ? 'surface' : 'home';
        if (origin === 'external' && onTv && !previewReturn) {
            if (!shellWindow || shellWindow.visible || !saver.start(mode, origin, false, mediaPlaying)) return false;
            shellWindow.mountSaver();
            return true;
        }
        return saver.start(mode, origin, grid, mediaPlaying);
    }
    ScreenSavers {
        id: saver
        host: home
        parent: external && home.onTv && !home.previewReturn ? home.shellWindow.saverSurface : home
        anchors.fill: parent
        z: homeMotion ? -1 : 109
        backdropSnapshot: external && home.onTv && !home.previewReturn ? home.shellWindow.saverSnapshot : ''
        onFinished: if (external && home.onTv && !home.previewReturn) home.shellWindow.unmountSaver()
        directory:home.saverDirectory; download:home.downloadAerial
        onSnoopyRemovalFinished: {
            if (error) confirmDialog.alert(Ui.text('Unable to Delete “%1”',snoopyPackageName(key)),Ui.text('Try again later.'));
            else if (key==='base' && selection==='Snoopy') {
                home.setPref('saverMinutes',0);
                changed();
            }
        }
        onSnoopyFailed:confirmDialog.alert(Ui.text('Unable to Download “%1”',snoopyPackageName(key)),Ui.text(message))
        foreground:!home.away && (!Window.window || Window.window.active)
        canIdle: !settings.open && !controlCenter.blocking && !appMenu.shown && !confirmDialog.blocking &&
                 !nameDialog.visible && !folderGrid.blocking && !recentTasks.visible && !appMotion.drawsCard &&
                 !home.visualEdit && home.mode !== 'shelf' &&
                 (home.onTv || !home.media.playing || (home.media.audioOnly && home.prefs.saverDuringAudio!==false))
        onChanged:if(settings.open && settings.stack.length && settings.stack[settings.stack.length-1].page.indexOf('saver')===0) home.refreshSettings()
    }
    MouseArea {
        anchors.fill: parent
        z: 110
        visible: saver.playing && (!saver.external || !!home.previewReturn)
        acceptedButtons: Qt.AllButtons
        onPressed: home.wakeScreenSaver()
        onWheel: home.wakeScreenSaver()
    }
    function chooseAerials() { aerialChooser.show(); }
    AerialChooser {
        id:aerialChooser;anchors.fill:parent;parent:underlying;z:2.5
        library:home.screenSaver.aerials;theme:settingsView
    }
    HomeArrival {
        id: arrival
        iconsReady: {
            if (!waiting) return true;
            if (!home.iconPackRead || (home.watchInventory && !home.inventoryReadOnce)) return false;
            var count=Math.min(home.apps.length,2*home.cols);
            if (!count || tileRepeater.count<count) return false;
            for (var i=0; i<count; ++i) {
                var t=tileRepeater.itemAt(i);
                if (!t || (!home.apps[i].gap && (!t.artReady || t.app.id!==home.apps[i].id))) return false;
            }
            return true;
        }
        ready: !!home.shownScene &&
               (!home.firstPicture(home.shelfApp) || !!home.shownScene.item)
    }
    AppTransition {
        id: appMotion; anchors.fill: parent; z: 72
        scale: home.previewReturn && saver.external ? saver.backdropZoom : 1
        cover: home.launchCover
        homeScene: launcherScene
        homeBackdropLayer: appLaunchFrost
        resolveReturnTarget: function(id, local, posterKey) {
            return (posterKey && home.posterTarget(id, posterKey)) || home.returnTarget(id, local);
        }
        lightAppearance: settingsView.light
        onExternalTransitionStarted: navigationFeedback.applicationStep(entering)
        onTapped: if (home.away && covered && home.previewReturn) home.previewReturn()
    }
    function frameRecord(name) { return handoff.frameRecord(name); }
    property alias previewFrames: appMotion.previewFrames
    property var launchCover: null
    readonly property url handoffFrame: recentTasks.exiting && recentTasks.destination ?
                                            (recentTasks.destination.image || '') : appMotion.recentImage
    function interruptLaunchCover() { appMotion.cancel(); }
    function checkUnmappedLaunch() { appMotion.checkUnmappedLaunch(); }
    readonly property Item previewScene: away && appMotion.drawsCard ? appMotion : underlying
    property var previewReturn: null
    readonly property bool externalCover: appMotion.covered
    function launchTile(id) {
        if (folderGrid.shown) {
            var first = folderGrid.page * folderGrid.capacity;
            for (var m = first; m < Math.min(first + folderGrid.capacity, folderGrid.members.length); m++)
                if (folderGrid.members[m].id === id) return folderGrid.tileAt(m);
            return null;
        }
        for (var i = 0; i < apps.length; i++)
            if (apps[i].id === id) return tileAt(i);
        return null;
    }
    function tileBounds(tile, landing) {
        if (!tile) return null;
        var a = tile.mapToItem(home, 0, 0);
        var b = tile.mapToItem(home, tile.width, tile.height);
        if (b.x <= 0 || b.y <= 0 || a.x >= width || a.y >= height) return null;
        if (landing) {
            // Aim at the settled focus pose even while the delegate is still growing underneath.
            var ratio = tile.focusScale / tile.scale;
            var w = (b.x - a.x) * ratio, h = (b.y - a.y) * ratio;
            return Qt.rect((a.x + b.x - w) / 2, (a.y + b.y - h) / 2 + tile.lift - tile.focusLift, w, h);
        }
        return Qt.rect(a.x, a.y, b.x-a.x, b.y-a.y);
    }
    function launchBounds(tile) {
        if (!tile || !tile.visible || tile.opacity <= 0 || tile.departing || settings.open || carouselFull) return null;
        var bounds = tileBounds(tile);
        if (!bounds || bounds.width <= 0 || bounds.height <= 0 ||
            bounds.x < 0 || bounds.y < 0 ||
            bounds.x + bounds.width > width || bounds.y + bounds.height > height) return null;
        return bounds;
    }
    function posterTarget(id, key) {
        if (mode !== 'shelf' || style !== 'row' || settings.open || shelfFaces.current < 0) return null;
        var face = faces.itemAt(shelfFaces.current);
        if (!face || !face.wall || !face.visible || face.scene.appId !== id) return null;
        var poster = face.focusedPoster();
        if (!poster || !poster.posterKey || (key && key !== poster.posterKey)) return null;
        var bounds = tileBounds(poster);
        return bounds ? {app: appById[id], tile: poster, bounds: bounds} : null;
    }
    function openingTarget(id) {
        var poster = pressTarget === 'card' && posterTarget(id, '');
        if (poster) return poster;
        var app = appById[id], tile = launchTile(id);
        if (!tile && (id === Cat.ESCAPE_ID || id === Cat.OWN_ID || id === 'com.palm.app.settings' || id === 'com.webos.app.quicksettings')) {
            app = appById[Cat.SETTINGS_ID]; tile = launchTile(Cat.SETTINGS_ID);
        }
        if (folderGrid.shown && tile && tile === folderGrid.tileAt(folderGrid.selected)) app = folderGrid.members[folderGrid.selected];
        var bounds = launchBounds(tile);
        return {app: app, tile: tile, bounds: bounds};
    }
    function returnTarget(id, local) {
        var tile = (!settings.open || local) && !carouselFull ? launchTile(id) : null;
        // A local app hides the entire Home scene until its return card starts.
        var bounds = tile && (local || tile.visible) && !tile.departing ? tileBounds(tile) : null;
        // The next row peeks out below the Dock. Its sliver is not a return target.
        if (!bounds || bounds.y + bounds.height/2 >= height || bounds.y + bounds.height/2 < 0) return null;
        if (folderGrid.shown) {
            folderGrid.selected = folderGrid.members.findIndex(function(member) { return member.id === id; });
        } else {
            var index = apps.findIndex(function(app) { return app.id === id; });
            var nextMode = row(index) > 0 ? 'grid' : 'home';
            // Seat the drawer under the full-screen card before measuring the landing point.
            seatingReturnFocus = true;
            selected = index;
            returningToDock = false;
            shelfDirection = 0;
            setMode(nextMode);
            drawerTravel.stop();
            gridProgress = grid ? 1 : 0;
            seatingReturnFocus = false;
            followFocus();
        }
        return {tile: tile, bounds: tileBounds(tile, true)};
    }
    readonly property bool waitingForReturnFrame: appMotion.waitingForReturnFrame
    function prepareReturn(owner, image) {
        var url = handoff.returnImage(owner, image);
        if (appMotion.covered) appMotion.recentImage = url;
        return url;
    }
    function returnFramePresented() { appMotion.returnFramePresented(); }
    property double activatedFromAppAt: 0
    readonly property bool returningFromHandoff: appMotion.parallelLaunch && appMotion.covered &&
                                                launchCover && !launchCover.engaged
    function becameActive() {
        if (recentTasks.visible) return;
        if (away || returningFromHandoff) {
            activatedFromAppAt = Date.now();
            away = false;
            handoff.returnCard();
        }
        refreshMedia();
    }
    onAwayChanged: if (away) { activatedFromAppAt = 0; appMotion.wentAway(); }
    function replayArrival() {
        if (appMotion.drawsCard || settings.open || folderGrid.blocking || controlCenter.blocking) return;
        if (mode !== 'home') openAt(0);
        arrival.replay();
    }
    // Manual ingress. Producers can attach an event JPEG directly as a data URL.
    function ringDoorbell(event, fromHomeAssistant) {
        if (!event || watchingDoorbell(event.cameraId)) return;
        passive.presentDoorbell({id:event.id, cameraId:event.cameraId, duration:event.duration, name:event.name || cameraName, thumbnail:event.thumbnail || "",
                                 stream:event.stream || ""}, fromHomeAssistant);
    }
    function watchingDoorbell(id) {
        return !!id && (passive.fullScreenCameraId===id ||
            (controlCenter.opened && controlCenter.item.cameraFullScreen && companionCamera && companionCamera.id===id));
    }
    function previewTextNotice(title, content) {
        passive.presentCompanion({title: title, content: content, duration: 10}, true);
    }
    function showNotification(kind, label, picture) {
        if (kind === 'doorbell') {
            ringDoorbell({name: label, thumbnail: picture, stream: cameraStream});
            return;
        }
        passive.presentNotice(kind, label, picture);
    }
    Loader {
        id: localOverlay
        active: !home.away && !home.externalCenter && (controlCenter.active || passive.noticeActive)
        sourceComponent: LocalOverlayScene {
            fullHeight: !!controlCenter.item && controlCenter.item.detailName==="audio" &&
                        (controlCenter.item.page==="audio" || controlCenter.item.morphing) && controlCenter.item.audioHeight>700
            scene: underlying
            fieldColumns: home.previewReturn && home.shellWindow ? home.shellWindow.sampleColumns : Region.columns
            sampleInterval: home.previewReturn && home.shellWindow ? Math.round(1000 / home.shellWindow.sampleHz) : Region.interval
        }
    }
    readonly property bool passiveGlassActive: passive.glassActive
    property bool floatingHudPending: false
    property Item floatingHudScene
    readonly property bool noticeOwnsSlot: passive.noticeActive
    PassiveHudHost {
        id: passive
        cameraHost: home
        outputGlyph: device.mixGlyph(home.volumeRoute || device.activeOutput || "tv_speaker")
        buttonHint: home.prefs.buttonHint || "LG Magic Remote"
        doNotDisturb: !!home.prefs.doNotDisturb
        cameraFeed: cameraFeedLoader
        cameraPlayer: home.cameraPlayer
        localSurface: home
        floatingSurface: home.floatingHudHost
        centerSurface: home.externalCenter ? home.shellWindow.controls : null
        backdropPending: home.externalCenter ? home.shellWindow.samplePending : home.away && home.floatingHudPending
        localScene: localOverlay.item
        volumeScene: underlying
        sampledScene: home.externalCenter ? home.shellWindow.liveScene : home.floatingHudScene
        away: home.away
        cameraPinned: home.cameraPinned
        slotReady: home.away || !status.visible
    }

    // ---- webOS ----
    signal previewReloadRequested()
    readonly property bool reloadingLauncher: reloadTimeout.running
    Timer {
        id: reloadTimeout; interval: 8000
        onTriggered: {
            if (settings.open) Qt.callLater(function() { if (settings.open) home.refreshSettings(); });
            home.reportFailure(Ui.text('Unable to Restart Launcher'), {errorText:'timeout'});
        }
    }
    function backupPassword(callback, confirm, importing) {
        // Explicitly accepting an empty field is different from backing out.
        var submitted = null;
        function afterClose() {
            nameDialog.closed.disconnect(afterClose);
            callback(settings.open ? submitted : null);
        }
        nameDialog.closed.connect(afterClose);
        nameDialog.edit('', 128, function(value) { submitted = value; },
                        Ui.text(confirm ? 'Confirm Backup Password' : 'Backup Password'),
                        confirm || importing ? '' : Ui.text('Leave blank to skip password protection.'), false, true);
    }
    function forgetMedia() {
        Store.forgetMedia();
        cacheFresh = false; tmdbRequest++; tmdbDates = {}; tmdbItems = {}; tmdbAsked = false;
        shelfLibrary.clearCachedMedia();
        // Prevent the persisted artwork request being replayed at service restart.
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {shelfCache: ''}
        }, function() {});
        saver.aerials.rotation.endRound();
        saver.aerials.refreshAutomatic();
    }
    function maintenanceRequest(action, data, done) {
        if (!onTv || previewReturn || !companionAddress) { done(null); return; }
        var path = '/ui/maintenance';
        data.action = action;
        if (action === 'info') { companion.request(path, data, done); return; }
        companion.request(path + '/prepare', {action:action}, function(reply) {
            if (!reply || !reply.token) { done(null); return; }
            data.token = reply.token;
            call('luna://com.webos.settingsservice/setSystemSettings', {
                app_id: appId, category: 'tvos-suite', settings: {powerRequest: 'maintenance:' + data.token}
            }, function(result) {
                if (result && result.returnValue) companion.request(path, data, done);
                else done(null);
            });
        });
    }
    function reloadLauncher() {
        if (reloadingLauncher) return;
        if (previewReturn || !onTv) { previewReloadRequested(); return; }
        reloadTimeout.start();
        refreshSettings();
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {powerRequest: 'reload:' + Date.now()}
        }, function(result) {
            if (result && result.returnValue) return;
            reloadTimeout.stop();
            if (settings.open) home.refreshSettings();
            home.reportFailure(Ui.text('Unable to Restart Launcher'), result);
        });
    }
    property bool restartingDevice: false
    Timer {
        id: deviceRestartTimeout
        interval: home.previewReturn || !home.onTv ? 900 : 15000
        onTriggered: {
            home.restartingDevice = false;
            if (settings.open) home.refreshSettings();
            if (home.onTv && !home.previewReturn)
                home.reportFailure(Ui.text('Unable to Restart Device'), {errorText:'timeout'});
        }
    }
    function restartDevice() {
        if (restartingDevice) return;
        restartingDevice = true;
        deviceRestartTimeout.start();
        refreshSettings();
        if (previewReturn || !onTv) return;
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {powerRequest: 'reboot:' + Date.now()}
        }, function(result) {
            if (result && result.returnValue) return;
            deviceRestartTimeout.stop();
            home.restartingDevice = false;
            if (settings.open) home.refreshSettings();
            home.reportFailure(Ui.text('Unable to Restart Device'), result);
        });
    }
    function requestStandby() {
        if (!onTv || previewReturn) return;
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {powerRequest: String(Date.now())}
        }, function(result) {
            if (!result || !result.returnValue) console.warn('Standby request failed');
        });
    }

    function call(uri, payload, done) {
        if (luna) luna.call(uri, payload || {}, done || function () {});
        else if (done) done({ returnValue: false, errorText: 'webOS connection unavailable' });
    }

    function serviceErrorDetail(result) {
        var reason = String(result && result.errorText || '');
        if (/permission|not permitted|\bdenied\b|not allowed|unauthori[sz]ed/i.test(reason))
            return Ui.text('The TV didn’t allow this action.');
        if (/not supported|unsupported/i.test(reason)) return Ui.text('This TV doesn’t support this action.');
        if (/timed?\s*out|no response/i.test(reason)) return Ui.text('The TV didn’t respond.');
        if (/service registration failed|connection unavailable|service.*(?:not running|unavailable|does not exist|not found)/i.test(reason))
            return Ui.text('Can’t connect to the TV service.');
        if (/not installed|app.*(?:not found|does not exist|doesn.t exist)|no such app|cannot find (?:the )?app/i.test(reason))
            return Ui.text('This app isn’t installed.');
        return '';
    }
    function reportFailure(title, result, earlierResult) {
        confirmDialog.alert(title, serviceErrorDetail(result) || serviceErrorDetail(earlierResult) || Ui.text('Unknown error.'));
    }
    function nonCardTarget(id) {
        if (id === Cat.ESCAPE_ID || id === 'com.palm.app.settings' || id === 'com.webos.app.quicksettings' || id === 'airplay') return true;
        var type = String((installed && installed[id] || {}).defaultWindowType || '').toLowerCase();
        return !!type && type !== 'card' && type !== '_webos_window_type_card';
    }
    function openTarget(id, name, request, systemTarget, coverTarget) {
        var title = Ui.text(systemTarget ? 'Unable to Open %1' : 'Unable to Open “%1”', name);
        if (nonCardTarget(id)) {
            request(function (result, earlier) {
                if (!result || result.returnValue !== true) reportFailure(title, result, earlier);
            });
            return;
        }
        handoff.openExternal(id, function (ticket) {
            request(function (result, earlier) {
                var success = !!result && result.returnValue === true;
                if (success && previewReturn) handoff.rememberPreview(id);
                appMotion.resolveLaunch(ticket, success, title, success ? '' :
                    serviceErrorDetail(result) || serviceErrorDetail(earlier) || Ui.text('Unknown error.'), away);
            });
        }, name, title, coverTarget || id);
    }
    function requestAppLaunch(payload, done) {
        var request = Object.assign({}, payload, {noSplash:true, spinner:false});
        call('luna://com.webos.applicationManager/launch', request, done);
    }
    function launchTarget(name, payload) {
        openTarget(payload.id, name, function (done) {
            requestAppLaunch(payload, done);
        }, payload.id === 'com.palm.app.settings' || payload.id === 'com.webos.app.quicksettings' || payload.id === Cat.ESCAPE_ID,
            payload.id === 'com.webos.app.quicksettings' ? '' : payload.id);
    }
    function openTvSettings() {
        launchTarget(Ui.text('System Settings'), { id: 'com.palm.app.settings', params: { target: 'general' } });
    }
    function openCenterDestination(destination, fromExternal) {
        if (destination === 'ethernet') {
            if (fromExternal && !previewReturn)
                call('luna://com.webos.applicationManager/launch',{id:appId,params:{activateType:'network',t:Date.now()}});
            else openNetworkSettings(fromExternal || away);
            return;
        }
        // webOS 12's voice overlay defaults to Universal Search without activateType.
        if (destination === 'search') {
            requestAppLaunch({id:'com.webos.app.voice'}, function(result) {
                if (!result || !result.returnValue)
                    reportFailure(Ui.text('Unable to Open “%1”', Ui.text('Search')), result);
            });
            return;
        }
        var panel = {
            game: {id:'com.palm.app.settings', params:{target:'ConnectBluetooth'}},
            accessibility: {id:'com.webos.app.accessibility'},
            restrictions: {id:'com.webos.app.familycare', params:{target:'parental'}}
        }[destination];
        if (panel) requestAppLaunch(panel, function(result) {
            if (!result || !result.returnValue) home.openTvSettings();
        });
    }

    function openFolder(editName) {
        var tile = tileAt(selected);
        if (tile && tile.folderView) {
            activeFolder = tile.folderView;
            activeFolder.open(editName);
        }
    }
    function openFolderForRenameWhenReady() {
        if (!renameAfterMenu || appMenu.shown || appMenu.reveal > 0.22) return;
        var folderId = renameAfterMenu;
        renameAfterMenu = '';
        if (apps[selected] && apps[selected].id === folderId) openFolder(true);
    }
    function launch(app) {
        if (app.folder) {
            openFolder(false);
            return;
        }
        if (app.id === Cat.SETTINGS_ID) {
            if (!onTv || prefs.settingsDestination === 'Launcher Settings') openSettings();
            else if (prefs.settingsDestination === 'Quick Settings') {
                launchTarget(Ui.text('Quick Settings'), { id: 'com.webos.app.quicksettings' });
            } else openTvSettings();
            return;
        }
        if (app.open) {
            openTarget(app.id, Ui.appName(app), function (done) {
                call(app.open, {}, function (r) {
                    if (r && r.returnValue === true) done(r);
                    else requestAppLaunch({id:app.id}, function (fallback) { done(fallback, r); });
                });
            });
            return;
        }
        launchTarget(Ui.appName(app), { id: app.id });
    }

    function openSystemHome() {
        launchTarget(Ui.text('System Home'), { id: Cat.ESCAPE_ID });
    }

    // ---- TMDB ----
    /* Each user brings their own TMDB API key (free, themoviedb.org/settings/api): Cat.DATA_DIR/tmdb.key on the TV,
       or .preview/tmdb.key on a computer. Without one the Top Shelf shows the apps' own splashes. */
    property string tmdbKey: ''
    function loadTmdbKey() {
        [onTv ? 'file://' + Cat.DATA_DIR + '/tmdb.key' : Qt.resolvedUrl('../../.preview/tmdb.key')].forEach(function (url) {
            var xhr = new XMLHttpRequest();
            xhr.onreadystatechange = function () {
                if (xhr.readyState !== XMLHttpRequest.DONE) return;
                var key = (xhr.responseText || '').replace(/[^0-9a-fA-F]/g, '');
                if (key.length >= 16) tmdbKey = key;
            };
            xhr.open('GET', url);
            try { xhr.send(); } catch (e) {}
        });
    }
    function loadCache() {
        var cache = Store.get('tmdb:localized', null) || (previewReturn ? Store.get('tmdb', null) : null), options = localeOptions();
        if (!cache || !cache.items) return false;
        var parts = String(cache.context || '').split('|');
        if (parts.length !== 3 || parts[0] !== options.region || parts[1] !== options.language ||
            !/^(10|[1-9])$/.test(parts[2])) return false;
        var items = {}, dates = {}, now = Date.now();
        Object.keys(cache.items).forEach(function (id) {
            var ts = (cache.dates || {})[id] || cache.ts;
            if (!ts || now - ts > shelfLibrary.retention) return;
            dates[id] = ts;
            items[id] = cache.items[id].slice(0, options.posterNumber);
            items[id].forEach(function (it) { if (it.logo) it.logo = Tmdb.pngLogo(it.logo); });
        });
        tmdbDates = dates;
        tmdbItems = items;
        // Serve available artwork immediately while a larger or newer catalogue is fetched.
        return Number(parts[2]) >= options.posterNumber && Object.keys(items).length > 0 &&
               Object.keys(cache.items).every(function(id){return now - dates[id] < Math.min(Tmdb.TTL,shelfLibrary.retention/2);});
    }
    Timer {
        interval: 300000; repeat: true; running: !!home.tmdbKey && !home.prefs.tmdbOff
        onTriggered: {
            var ids = Object.keys(home.tmdbDates);
            if (!ids.length || ids.some(function(id){return Date.now()-home.tmdbDates[id] >= Math.min(Tmdb.TTL,shelfLibrary.retention/2);}))
                home.refreshTmdb();
        }
    }
    function refreshTmdb() {
        if (!tmdbKey) return;
        var options = localeOptions(), context = Locale.context(options), request = ++tmdbRequest;
        var discoveryApps = Cat.tmdbApps(candidates).filter(function (app) {
            return TopShelf.usesDiscovery(app, shelfOverrides[app.id], shelfLibrary.feeds[app.id]);
        });
        Tmdb.refresh(tmdbKey, discoveryApps, function (fresh, unavailable) {
            if (request !== tmdbRequest || context !== Locale.context(localeOptions())) return;
            fresh = fresh || {};
            var dates = {}, now = Date.now();
            Object.keys(fresh).forEach(function(id){dates[id]=now;});
            // A partial network failure must not evict another provider's usable posters.
            discoveryApps.forEach(function (app) {
                var id = app.id;
                if (!fresh[id] && tmdbItems[id] && now - tmdbDates[id] <= shelfLibrary.retention) {
                    fresh[id] = tmdbItems[id]; dates[id] = tmdbDates[id];
                }
            });
            tmdbDates = dates;
            tmdbItems = fresh;
            Store.set('tmdb:localized', { dates: dates, context: context, items: fresh });
            rev++;
            render(true);
        }, options);
    }

    function tmdbStyle(i) {
        var app = apps[i];
        var view = app && shelfViews[app.id];
        return view && (!prefs.tmdbOff || (view.mediaType === 'music' || view.mediaType === 'library')) && view.items.length ? view.style : 'none';
    }
    function styleOf(i) { return apps[i] && apps[i].id === revealedId ? tmdbStyle(i) : 'none'; }
    function itemsOf(i) {
        var app = apps[i];
        return app && shelfViews[app.id] ? shelfViews[app.id].items : [];
    }

    function firstPicture(index) {
        var items = itemsOf(index);
        if (!items.length || tmdbStyle(index) === 'none') return '';
        return tmdbStyle(index) === 'row' ? items[0].card : items[0].backdrop;
    }
    function pictureReady(index) {
        var warm = firstPictures.itemAt(index < cols ? index : cols);
        return warm && warm.appIndex === index && warm.status === Image.Ready &&
               String(warm.source) === String(firstPicture(index));
    }
    function wallTexture(slot, index, url) {
        if (!url || index > 2) return null;
        var group = slot >= 0 ? slot : cols;
        var picture = index === 0 ? firstPictures.itemAt(group) : wallPictures.itemAt(2 * group + index - 1);
        return picture && picture.status === Image.Ready && String(picture.source) === String(url) ? picture : null;
    }
    function armReveal() {
        revealTimer.stop();
        var app = apps[shelfApp];
        revealedId = app && pictureReady(shelfApp) ? app.id : '';
        if (app && ((!prefs.tmdbOff && app.tmdb) || tmdbStyle(shelfApp) !== 'none')) {
            revealTimer.index = shelfApp;
            revealTimer.restart();
        }
    }
    function showReadyPicture(index) {
        if (index < 0 || index !== shelfApp || selected !== index || !pictureReady(index)) return;
        var id = apps[index].id;
        if (revealedId !== id) { revealedId = id; render(true); }
    }
    function reveal(index) {
        if (index !== shelfApp || !apps[index]) return;
        if (!prefs.tmdbOff && !tmdbAsked && tmdbKey) { tmdbAsked = true; if (!cacheFresh || !tmdbItems['com.apple.appletv']) refreshTmdb(); }
        showReadyPicture(index);
    }
    onTmdbKeyChanged: if (tmdbKey && apps[shelfApp] && apps[shelfApp].tmdb && !revealTimer.running) reveal(shelfApp)

    property bool iconPackRead: false
    property bool inventoryReadOnce: false
    property var iconPackApps: ({})
    property url iconPackRoot: Qt.resolvedUrl('../../assets/icon-packs/')
    property url customIconFolder: Cat.dataUrl('custom/icons')
    CustomIcons { id: userIcons; folder: home.customIconFolder; onIconsChanged: if (home.apps.length) home.updateApps() }
    property int iconResourceRevision: 0
    property int shelfDirection: 0
    function readIconPack(done) {
        var revision = iconResourceRevision;
        var request = new XMLHttpRequest();
        request.onreadystatechange = function () {
            if (request.readyState !== XMLHttpRequest.DONE || revision !== iconResourceRevision) return;
            iconPackRead = true;
            try {
                var pack = JSON.parse(request.responseText);
                if (pack.schemaVersion !== 1 || !pack.apps) throw new Error('Invalid icon pack');
                iconPackApps = pack.apps;
            }
            catch (e) { if (done) done(false); return; }
            updateApps();
            if (settings.open) refreshSettings();
            if (done) done(true);
        };
        request.open('GET', iconPackRoot + 'index.json');
        try { request.send(); } catch (e) { iconPackRead=true; if (done) done(false); }
    }
    function sceneFor(index, forDrag) {
        var slot = index < cols ? index : -1;
        return ShelfScene.scene(apps[index], slot, forDrag ? tmdbStyle(index) : styleOf(index),
                               itemsOf(index), page, card, shelfDirection, forDrag || (slot >= 0 && mode !== 'grid'));
    }

    // ---- Modes and layout ----
    function setMode(next) {
        if (next !== mode) pointerLockUntil = Date.now() + 480;
        mode = next;
    }

    // Apply the derived state: the Top Shelf style, the scene, the carousel timer.
    function render(fresh, turn) {
        style = editing ? dragScene.style : styleOf(shelfApp);
        if (style === 'none' && mode === 'shelf') setMode('home');
        if (fresh) rev++;
        scheduleCarousel();
        if (editing) { backdrop.show(dragScene); return; }
        if ((grid || returningToDock) && shownScene) return;
        if (apps[shelfApp] && (shelfApp === selected || mode === 'shelf')) {
            var scene = sceneFor(shelfApp);
            scene.turn = turn || null;
            backdrop.show(scene);
        }
    }

    function turnPage(step, automatic) {
        if (!automatic) {
            if (!backdrop.acceptsManualPage()) return;
            pagerIdle.arm();
        }
        var count = itemsOf(shelfApp).length;
        if (count < 2) return;
        var target = page % count + step;
        if (!automatic && (target < 0 || target >= count)) return;
        var next = (target + count) % count;
        var wrap = automatic && next === 0;
        var bridge = wrap && count > 2 && rewindPicture.status === Image.Ready &&
                     String(rewindPicture.source) === itemsOf(shelfApp)[1].backdrop;
        page = bridge ? 1 : next;
        pill = 0;
        render(false, { direction: wrap ? -1 : step, automatic: automatic, wrap: wrap, bridge: bridge });
    }

    function scheduleCarousel() {
        var items = itemsOf(shelfApp);
        if (editing || returningToDock || settings.open || shelfApp !== selected || mode !== 'home' || styleOf(shelfApp) !== 'carousel' ||
            items.length < 2) { carouselTimer.stop(); return; }
        var url = items[page % items.length].backdrop;
        var appId = apps[shelfApp].id;
        var ready = !!shownScene && shownScene.appId === appId && shownScene.style === 'carousel' && shownScene.src === url;
        // Start a full hold when the artwork appears. A failed download still yields to the next page.
        var key = JSON.stringify([appId, page, url, ready, mode, pill]);
        if (carouselTimer.running && carouselTimer.heldPage === key) return;
        carouselTimer.heldPage = key;
        carouselTimer.deadline = Date.now() + carouselMs;
        carouselTimer.interval = Math.min(500, carouselMs);
        carouselTimer.restart();
    }

    function followFocus() {
        if (grid) { returningToDock = false; shelfTimer.stop(); revealTimer.stop(); return; }
        if (returningToDock) {
            shelfTimer.stop();
            if (dockSeated) dockDwell.seatedAt = Date.now();
            return;
        }
        if (selected !== shelfApp) shelfTimer.restart();
        else { shelfTimer.stop(); showReadyPicture(selected); }
    }

    function tileAt(i) { return tileRepeater.itemAt(i); }

    function move(dx, dy) {
        var col = selected % cols, next = selected;
        if (dx) {
            if (col + dx < 0 || col + dx >= cols || selected + dx >= apps.length) return;
            next = selected + dx;
        } else {
            var r = row(selected) + dy, lastRow = row(apps.length - 1);
            if (r < 0 || r > lastRow) return;
            next = Math.min(r * cols + col, apps.length - 1);
            while (next > r * cols && apps[next].gap) next--;
        }
        if (apps[next].gap) return;
        focusTile(next, dx, dy);
    }

    function focusTile(index, dx, dy) {
        if (index === selected && mode !== 'shelf') return;
        tileFocusStep++;
        shelfDirection = !dy && row(selected) === 0 && row(index) === 0 ?
                    (index > selected ? 1 : index < selected ? -1 : 0) : 0;
        var oldMode = mode;
        backdrop.discardPending();
        selected = index;
        if (oldMode === 'grid' && row(selected) === 0) returningToDock = true;
        setMode(row(selected) > 0 ? 'grid' : 'home');
        if (oldMode !== mode || selected === shelfApp) render();
        else carouselTimer.stop();
        followFocus();
    }

    function press() {
        var app = mode === 'shelf' ? apps[shelfApp] : apps[selected];
        if (!app || app.gap) return;
        if (app.folder && mode !== 'shelf') {
            pressTarget = '';
            launch(app);
            return;
        }
        if (mode === 'shelf' && style === 'carousel' && (!shownScene || shownScene.appId !== app.id || !shownScene.item)) return;
        if (carouselFull) {
            if (filmTurning) return;
            pagerIdle.arm();
            if (!filmDetails) { filmDetails = true; pill = 0; return; }
        }
        var item = mode !== 'shelf' ? null : style === 'row' ? itemsOf(shelfApp)[card] : shownScene.item;
        var buttons = TopShelf.focusButtons(item);
        var role = style === 'row' ? (buttons.indexOf('display') >= 0 ? 'display' : 'play') : buttons[pill];
        if (item && item.artworkKey && !item[role + 'Action']) return;
        pressTarget = mode === 'shelf' ? (style === 'row' ? 'card' : role === 'play' ? 'play' : 'info') : 'tile';
        pressTimer.restart();
        var action = item && item[role + 'Action'];
        if (action) {
            if (onTv && app.id === 'org.xbmc.kodi' && action.kodiToken)
                kodiPlayback.begin(action.kodiToken, item.name || '');
            else launchTarget(Ui.appName(app), {id:app.id, params:action});
        } else launch(app);
    }
    property string pressTarget: ''
    Timer {
        id: pressTimer
        interval: 110
        onTriggered: home.pressTarget = ''
    }

    function gridKey(key) {
        if (key === Qt.Key_Left) move(-1, 0);
        else if (key === Qt.Key_Right) move(1, 0);
        else if (key === Qt.Key_Down) move(0, 1);
        else if (key === Qt.Key_Up) {
            if (row(selected) > 0) move(0, -1);
            else enterShelf();
        } else return false;
        return true;
    }

    function commitShelf() {
        returningToDock = false;
        shelfTimer.stop();
        shelfApp = selected;
        page = 0; card = 0;
        armReveal();
        render();
    }
    function enterShelf() {
        if (shelfApp !== selected) commitShelf();
        if (interactiveShelf !== 'row' && interactiveShelf !== 'carousel') return;
        pill = 0;
        setMode('shelf');
        render();
    }

    function shelfKey(key, back) {
        var n = itemsOf(shelfApp).length;
        if (styleOf(shelfApp) === 'carousel') {
            if (key === Qt.Key_Left || key === Qt.Key_Right) {
                turnPage(key === Qt.Key_Left ? -1 : 1, false);
            } else if (filmDetails && back) {
                filmDetails = false; pill = 0; pagerIdle.arm();
            } else if (filmDetails && (key === Qt.Key_Up || key === Qt.Key_Down)) {
                if (filmTurning) return true;
                pill = key === Qt.Key_Up ? 0 : Math.max(0, TopShelf.focusButtons(itemsOf(shelfApp)[page]).length - 1); pagerIdle.arm();
            } else if (key === Qt.Key_Down || back) {
                setMode('home'); render();
            } else if (key === Qt.Key_Up) pagerIdle.arm();
            else return false;
            return true;
        }
        if (key === Qt.Key_Down || back) { setMode('home'); pill = 0; render(); return true; }
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            if (n < 2) return true;
            var next = card + (key === Qt.Key_Left ? -1 : 1);
            if (itemsOf(shelfApp)[0].shape === 'inset') next = (next + n) % n;
            if (next >= 0 && next < n) { card = next; render(); }
        } else if (key !== Qt.Key_Up) return false;
        return true;
    }

    // ---- App list ----
    property var sources: []
    function readSources() {
        if (!onTv) return;
        call('luna://com.webos.service.eim/getAllInputStatus', {}, function (r) {
            if (!r || !r.returnValue || !Array.isArray(r.devices)) return;
            var next = [];
            r.devices.forEach(function (d) {
                if (d.appId) next.push({ id: d.appId, label: d.label || d.id, port: d.id, connected: d.connected === true });
            });
            if (JSON.stringify(next) === JSON.stringify(sources)) return;
            sources = next;
            Store.set('inputInventory', next);
            updateApps();
            if (settings.open) refreshSettings();
        });
    }
    Timer { interval: 3000; repeat: true; running: home.onTv; onTriggered: home.readSources() }
    function sourcePref(id) { return (prefs.sources || {})[id] || {}; }
    function visibilityLabel(shown) { return Ui.text(shown ? 'Shown' : 'Hidden'); }
    function sourceVisibilityLabel(mode) {
        if (mode === 'On' || mode === 'Off') return visibilityLabel(mode === 'On');
        return Ui.text('Automatic');
    }
    function changeSource(id, key, value) {
        var next = JSON.parse(JSON.stringify(prefs.sources || {}));
        if (!next[id]) next[id] = {};
        next[id][key] = value;
        setPref('sources', next);
        updateApps();
        refreshSettings();
    }
    function storeState() {
        return { order: Store.get('order', null), seen: Store.get('seen', null), hidden: Store.get('hidden', []) };
    }
    function saveOrder() { Store.set('order', apps.filter(Cat.movable).map(function (a) { return a.id; })); }
    function isHidden(id) { return Cat.isHidden(id, storeState()); }
    function setHidden(id, hide) {
        var hidden = Store.get('hidden', []).filter(function (h) { return h !== id; }), seen = Store.get('seen', {}) || {};
        if (hide) hidden.push(id);
        else if (seen[id] === 'hidden') { seen[id] = 'shown'; Store.set('seen', seen); }
        Store.set('hidden', hidden);
    }

    function updateApps(animateLayout) {
        if (animateLayout) layoutSettle.restart();
        if (pendingMove && moveExit.running) return;
        var focusId = apps[selected] && apps[selected].id, shelfId = apps[shelfApp] && apps[shelfApp].id;
        var st = storeState();
        var hadSeen = !!st.seen;
        var r = Cat.arrange(installed, st, [appId, Cat.OWN_ID], { storeIcons: prefs.storeIcons !== false,
            iconRevision: iconResourceRevision,
            sources: sources, sourcePrefs: prefs.sources, folders: prefs.folders,
            uiRoot: Qt.resolvedUrl("../../assets/ui/").toString(), artworkRoot: iconPackRoot.toString(), customIcons: userIcons.icons, layers: prefs.layeredArtwork === false ? null : iconPackApps });
        if (installed && (st.seen || hadSeen)) Store.set('seen', st.seen);
        apps = r.apps;
        candidates = r.candidates;
        var byId = {};
        apps.forEach(function (a) { byId[a.id] = a; });
        appById = byId;
        var saved = Store.get('order', []) || [];
        if (installed) {
            var visibleIds = apps.map(function (a) { return a.id; });
            var missingInputs = sources.filter(function (d) { return visibleIds.indexOf(d.id) < 0; });
            var order = saved.filter(function (id) {
                return !missingInputs.some(function (d) { return d.id === id; });
            });
            visibleIds.forEach(function (id) { if (order.indexOf(id) < 0) order.push(id); });
            if (JSON.stringify(saved) !== JSON.stringify(order)) Store.set('order', order);
        }
        var ids = apps.map(function (a) { return a.id; });
        Cat.syncAppModel(appModel, ids);
        if (editing && ids.indexOf(focusId) < 0) dragScene = null;
        var last = Math.max(0, apps.length - 1);
        selected = ids.indexOf(focusId) >= 0 ? ids.indexOf(focusId) : Math.min(selected, last);
        shelfApp = ids.indexOf(shelfId) >= 0 ? ids.indexOf(shelfId) : Math.min(shelfApp, last);
        if (mode !== 'shelf') mode = row(selected) > 0 ? 'grid' : 'home';
        render(true);
    }

    // The installed-app list: tools/apps-watch.sh (root, started at boot) follows SAM's list and writes it as
    // apps.json into Cat.DATA_DIR; read it here every 10 s (parsed only when it changed).
    property bool watchInventory: onTv
    property int inventoryRead: 0
    property string appsText: ''
    function readApps() {
        if (!watchInventory) return;
        var sequence = ++inventoryRead;
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || sequence !== inventoryRead) return;
            inventoryReadOnce = true;
            var text = xhr.responseText;
            if (!text || text === appsText) return;
            var r;
            try { r = JSON.parse(text); } catch (e) { return; }
            if (!r || !r.apps) return;
            var map = {};
            r.apps.forEach(function (a) { map[a.id] = a; });
            appsText = text;
            receiveInventory(map);
            if (settings.open) refreshSettings();
        };
        xhr.open('GET', 'file://' + Cat.DATA_DIR + '/apps.json');
        try { xhr.send(); } catch (e) { inventoryReadOnce=true; }
    }
    Timer { interval: 10000; repeat: true; running: home.watchInventory; onTriggered: home.readApps() }

    // ---- Edit mode (hold OK on an icon) ----
    Timer {
        id: editIdle
        interval: 30000
        running: home.editing || home.visualEdit
        onTriggered: {
            if (home.editing) home.finishEditing();
            home.visualEdit = false;
            home.render();
        }
    }
    function touchEditTimer() { if (editing || visualEdit) editIdle.restart(); }
    function startVisualEdit() {
        if (editing) finishEditing();
        closeSettings(true);
        visualEdit = true;
        pressTimer.stop(); holdTimer.stop(); pressTarget = '';
        setMode('grid');
        render();
    }
    function chooseEditApp(index) {
        if (!Cat.movable(apps[index])) return;
        selected = index;
        startEditing();
    }
    function placeEditApp(index) {
        if (!Cat.movable(apps[index])) return;
        moveGrabbedApp(index);
        finishEditing();
    }
    function moveGrabbedApp(index) {
        var from = selected, entersDock = row(from) > 0 && row(index) === 0;
        if (from !== index) tileFocusStep++;
        var shelfId = apps[shelfApp].id;
        var list = apps.slice();
        list.splice(index, 0, list.splice(from, 1)[0]);
        apps = list;
        appModel.move(from, index, 1);
        selected = index;
        shelfApp = list.map(function (entry) { return entry.id; }).indexOf(shelfId);
        setMode(row(index) > 0 ? 'grid' : 'home');
        if (entersDock && dragScene.appId !== apps[index].id) {
            shelfDirection = 0;
            shelfApp = index;
            page = 0; card = 0;
            armReveal();
            dragScene = sceneFor(index, true);
        }
        if (revealTimer.running) revealTimer.index = shelfApp;
        render();
    }
    function startEditing() {
        var app = apps[selected];
        if (!Cat.movable(app)) return;
        returningToDock = false;
        shelfTimer.stop();
        backdrop.discardPending();
        dragScene = shownScene || sceneFor(shelfApp, true);
        render(true);
    }
    function finishEditing() {
        dragScene = null;
        saveOrder();
        if (row(selected) === 0 && shelfApp !== selected) commitShelf();
        else render();
    }
    function editKey(key, back) {
        if (back) { finishEditing(); return true; }
        var col = selected % cols, to = -1;
        if (key === Qt.Key_Left) { if (col > 0) to = selected - 1; }
        else if (key === Qt.Key_Right) { if (col < cols - 1 && selected + 1 < apps.length) to = selected + 1; }
        else if (key === Qt.Key_Up) { if (selected >= cols) to = selected - cols; }
        else if (key === Qt.Key_Down) { if (row(selected) < row(apps.length - 1)) to = Math.min(selected + cols, apps.length - 1); }
        else return false;
        if (to >= 0 && !Cat.movable(apps[to])) to = -1;
        if (to < 0) return true;
        moveGrabbedApp(to);
        saveOrder();
        return true;
    }

    // ---- Settings ----
    function setPref(name, value) { var p = {}; for (var key in prefs) p[key] = prefs[key]; p[name] = value; prefs = p; Store.set('prefs', p); }
    function onOff(on) { return Ui.text(on ? 'On' : 'Off'); }

    function reorderFolderMember(folderId, memberId, targetId) {
        var folders = JSON.parse(JSON.stringify(prefs.folders || []));
        var folder = folders.filter(function (f) { return f.id === folderId; })[0];
        if (!folder) return;
        var from = folder.members.indexOf(memberId), to = folder.members.indexOf(targetId);
        if (from < 0 || to < 0 || from === to) return;
        folder.members.splice(to, 0, folder.members.splice(from, 1)[0]);
        setPref('folders', folders);
        updateApps();
    }
    property var pendingMove: null
    property var arrivingMove: null
    Timer { id: moveExit; interval: FocusMotion.tileExitMs; onTriggered: home.finishFolderMove() }
    Timer { id: layoutSettle; interval: 360; onTriggered: home.arrivingMove = null }
    function moveToFolder(app, target) {
        if (pendingMove) finishFolderMove();
        var list = JSON.parse(JSON.stringify(prefs.folders || []));
        var source = '';
        list.forEach(function (f) { if (f.members.indexOf(app.id) >= 0) source = f.id; });
        if (source === target) return;
        if (target === 'new') {
            target = 'folder:' + Date.now();
            list.push({ id: target, name: Ui.text('Folder'), members: [] });
        } else if (target && !list.some(function (f) { return f.id === target; })) return;
        list.forEach(function (f) {
            f.members = f.members.filter(function (id) { return id !== app.id; });
            if (f.id === target) f.members.push(app.id);
        });
        pendingMove = {id: app.id, source: source, target: target};
        setPref('folders', list.filter(function (f) { return f.members.length; }));
        if (settings.open) finishFolderMove();
        else moveExit.restart();
    }
    function finishFolderMove() {
        var change = pendingMove;
        if (!change) return;
        moveExit.stop();
        arrivingMove = change;
        // Retire the old delegate while it is still transparent.
        updateApps(true);
        pendingMove = null;
        if (folderGrid.shown && change.source === folderGrid.folderId && appById[change.source]) return;
        var focus = apps.map(function (a) { return a.id; }).indexOf(change.target || change.id);
        if (focus >= 0) openAt(focus);
    }
    function renameFolder(folder) {
        nameDialog.edit(folder.name, 64, function (value) {
            var list = JSON.parse(JSON.stringify(prefs.folders || []));
            list.forEach(function (f) { if (f.id === folder.id) f.name = value || f.name || Ui.text('Folder'); });
            setPref('folders', list);
            updateApps();
            if (settings.open) refreshSettings();
        }, settings.open ? Ui.text('Rename Folder') : '');
    }

    property var runningIds: []
    function refreshRunning() {
        call('luna://com.webos.applicationManager/running', {}, function (r) {
            runningIds = ((r && r.running) || []).map(function (a) { return a.id; });
            if (settings.open) refreshSettings();
        });
    }
    property var loadPreviewIcons: null
    property bool fetchingPack: false
    property bool packFailed: false
    function updateIconResources() {
        if (fetchingPack || iconRefresh.busy) return;
        if (!onTv || previewReturn) { iconRefresh.begin(); return; }
        fetchingPack = true;
        refreshSettings();
        maintenanceRequest('icons', {}, function(reply) {
            packFailed = !reply || !reply.icons;
            fetchingPack = false;
            iconRefresh.begin();
        });
    }
    Timer {
        id: previewIconLoad
        // Give the local preview one worker poll, as on TV, before reading its snapshot.
        interval: iconRefresh.interval
        onTriggered: {
            var token = iconRefresh.requestId;
            var local = home.loadPreviewIcons && home.loadPreviewIcons();
            if (local && local.installed) {
                home.receiveInventory(local.installed);
                iconRefresh.finish(token, 'preview');
            } else iconRefresh.finish(token, 'failed');
        }
    }
    KodiPlayback {
        id: kodiPlayback
        statusFile: Cat.dataUrl('kodi-play.status')
        onRequested: home.openTarget('org.xbmc.kodi', Ui.appName(home.appById['org.xbmc.kodi']) || 'Kodi', function (done) {
            home.call('luna://com.webos.settingsservice/setSystemSettings',
                      {app_id:Cat.OWN_ID, category:'tvos-suite', settings:{kodiPlay:token}}, function (r) {
                if (kodiPlayback.requestId !== token) { done({returnValue:false}); return; }
                if (!r || !r.returnValue) { kodiPlayback.requestId = ''; done(r); return; }
                home.requestAppLaunch({id:'org.xbmc.kodi', launchPointId:'org.xbmc.kodi_default'}, function (reply) {
                    if ((!reply || !reply.returnValue) && kodiPlayback.requestId === token) kodiPlayback.requestId = '';
                    done(reply);
                });
            });
        })
        onFailed: confirmDialog.alert(Ui.text('Unable to Play “%1”', title), Ui.text('Playback couldn’t start in “Kodi”.'))
    }
    IconRefresh {
        id: iconRefresh
        statusFile: Cat.dataUrl('refetch.status')
        monitorWorker: home.watchInventory
        onBusyChanged: if (settings.open) home.refreshSettings()
        onRequested: {
            ++home.iconResourceRevision;
            home.readIconPack(function (ok) {
                if (requestId !== token) return;
                if (!ok) { finish(token, 'failed'); return; }
                if (!monitorWorker) {
                    previewIconLoad.start();
                    return;
                }
                home.call('luna://com.webos.settingsservice/setSystemSettings',
                          {app_id: Cat.OWN_ID, category: 'tvos-suite', settings: {refetch: token}}, function (r) {
                    if (!r || r.returnValue !== true) finish(token, 'failed', r);
                });
            });
        }
        onCompleted: {
            if (home.packFailed && outcome === 'updated') outcome = 'partial';
            if (outcome === 'updated' || outcome === 'partial') { home.readApps(); home.updateApps(); }
            if (outcome === 'preview' || outcome === 'updated') {
                confirmDialog.alert(Ui.text('Icon Resources Updated'), outcome === 'preview'
                    ? Ui.text('The icons in this preview have been reloaded.') : Ui.text('Your app icons are up to date.'));
            } else {
                var message = outcome === 'timeout' ? Ui.text('The icon update couldn’t be confirmed.')
                    : outcome === 'partial' ? Ui.text('Some icons couldn’t be updated. Try again later.')
                    : home.serviceErrorDetail(result) || Ui.text('Try again later.');
                confirmDialog.alert(Ui.text('Unable to Update Icons'), message);
            }
        }
    }
    function askQuit(app, afterMenu) {
        confirmDialog.prepare(Ui.text('Quit “%1”?', Ui.appName(app)),
                              Ui.text('Unsaved changes may be lost.'), Ui.text('Quit'), 'destructive',
                              function () { quitApp(app); });
        if (!afterMenu) confirmDialog.present(false);
    }
    function quitApp(app) {
        var name = Ui.appName(app);
        call('luna://com.webos.applicationManager/closeByAppId', { id: app.id }, function (r) {
            if (!r || r.returnValue !== true) reportFailure(Ui.text('Unable to Quit “%1”', name), r);
            if (settings.open) refreshRunning();
        });
    }

    QtObject {
        id: settings
        property bool open: false
        property var stack: []
        property bool saverDisabledNotice: false
    }
    function refreshSettings(direction) {
        var level = settings.stack[settings.stack.length - 1];
        if (direction && /^(about|maintenance|backups|speaker-component|updates)$/.test(level.page))
            settingsPages.maintenance.loadInfo(level.page);
        var pg;
        if (level.parentPage) {
            var owner = settingsPages.pageFor(level.parentPage).rows[level.parentIndex];
            if (!owner || !owner.choices) {
                settings.stack = settings.stack.slice(0, -1);
                refreshSettings(-1);
                return;
            }
            pg = settingsPages.choicePage(owner, level.choiceOrder);
        } else pg = settingsPages.pageFor(level.page);
        if (level.page === 'apps' || level.page === 'lg-apps') {
            var active = settingsView.currentPanel;
            var anchor = level.returnPage || (active.pageId === level.page && active.selection.page);
            if (anchor) {
                var found = pg.rows.map(function (row) { return row.page; }).indexOf(anchor);
                if (found >= 0) level.index = found;
            }
            level.returnPage = '';
        }
        level.index = pg.rows.length ? Math.max(0, Math.min(level.index, pg.rows.length - 1)) : -1;
        if (level.index >= 0 && (pg.rows[level.index].plain || pg.rows[level.index].hidden)) {
            var next = level.index;
            while (next < pg.rows.length && (pg.rows[next].plain || pg.rows[next].hidden)) ++next;
            if (next === pg.rows.length) {
                next = level.index - 1;
                while (next >= 0 && (pg.rows[next].plain || pg.rows[next].hidden)) --next;
            }
            level.index = next;
        }
        if (direction > 0 && settings.stack.length > 1)
            settings.stack[settings.stack.length - 2].scrollOffset = settingsView.currentPanel.scrollDestination;
        settingsView.present(level.page, pg, level.index, direction || 0, level.scrollOffset);
    }
    readonly property alias deviceStatus: device
    readonly property string currentSettingsPage: settings.open && settings.stack.length ? settings.stack[settings.stack.length-1].page || '' : ''
    property bool selectingAirPlay: false
    property int audioCheck: 0
    function selectAirPlayOutput() {
        var request = ++audioCheck;
        function checked(reply) {
            if (request !== audioCheck || currentSettingsPage !== 'audioOutput') return;
            if (!reply || reply.error) {
                confirmDialog.alert(Ui.text('Unable to Complete Request'), Ui.text('Try again later.'));
                return;
            }
            if (!reply.component) {
                confirmDialog.alert(Ui.text('AirPlay Speakers Not Installed'),
                    Ui.text('The AirPlay Speakers component is required to play audio over AirPlay.'));
                return;
            }
            selectingAirPlay = true;
            refreshSettings();
        }
        if (previewReturn) checked({component:settingsPages.maintenance.installed});
        else maintenanceRequest('info', {page:'airplay'}, checked);
    }
    onCurrentSettingsPageChanged: {
        ++audioCheck;
        if (currentSettingsPage !== 'preferences' && legalLoader.item) legalLoader.item.opened = false;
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
        transport: home.luna
        watchingNetwork: controlCenter.opened || home.networkPageOpen
        previewAudio: !!home.previewReturn
        watchingAudio: controlCenter.opened || home.currentSettingsPage==='av' || home.inAudioPicker
        audioPickerOpen: home.inAudioPicker || (controlCenter.opened && controlCenter.item.page==='audio')
        onOutputsChanged: Qt.callLater(home.refreshOutputPage)
        onActiveOutputChanged: Qt.callLater(home.refreshOutputPage)
        onLocalEnabledChanged: Qt.callLater(home.refreshOutputPage)
        onRemoteOutputsChanged: Qt.callLater(home.refreshOutputPage)
        onConnectingOutputsChanged: Qt.callLater(home.refreshOutputPage)
        onPendingOutputChanged: Qt.callLater(home.refreshOutputPage)
        onReadingAudioChanged: if (!outputs.length) Qt.callLater(home.refreshOutputPage)
        onAudioFailed: {
            controlCenter.dismiss();
            home.reportFailure(Ui.text('Unable to Change Audio Output'),result);
        }
        watchingTimer: controlCenter.opened
        onNetworkChanged: Qt.callLater(function(){ if (home.networkPageOpen) home.refreshSettings(); })
        onSaved: if (controlCenter.opened) controlCenter.item.timerSaved(duration)
        onFailed: {
            controlCenter.dismiss();
            home.reportFailure(Ui.text('Unable to Change the Sleep Timer'),result);
        }
    }
    function openNetworkSettings(external) {
        if (external) { appMotion.cancel(); away=false; settings.open=false; }

        if (networkPageOpen) return;
        openPage('network',external);
        var index=settingsPages.pageFor('top').rows.map(function(r){return r.page;}).indexOf('network');
        settings.stack=[{page:'top',index:index},{page:'network',index:0}];
        refreshSettings(0);
    }
    function openSettings() { openPage('top'); }
    function resumeLauncherSettings() {
        handoff.rememberSettings();
        settingsFade.animated = false;
        settings.open = true;
        carouselTimer.stop();
        appMotion.adoptSettings(launcherSettingsApp, settingsView);
        refreshSettings();
    }
    function openPage(id,forceFree) {
        handoff.rememberSettings();
        if (!settings.open) navigationFeedback.applicationStep(true);
        settingsView.reset();
        settings.stack = [{ page: id, index: 0 }];
        if (/^(about|maintenance|backups|speaker-component|updates)$/.test(id)) settingsPages.maintenance.loadInfo(id);
        var tile = launchTile(Cat.SETTINGS_ID);
        var bounds = forceFree ? null : launchBounds(tile);
        var entry = appById[Cat.SETTINGS_ID] || {id:Cat.SETTINGS_ID,name:Ui.text('Settings')};
        var animates = !settings.open && (!arrival.waiting || forceFree) && !controlCenter.blocking &&
                       appMotion.open(entry, tile, bounds, settingsView, null, null);
        settingsFade.animated = !animates;
        settings.open = true;
        carouselTimer.stop();
        refreshSettings();
    }
    function closeSettings(instant) {
        if (!settings.open) return;
        settings.saverDisabledNotice = false;
        if (!instant) navigationFeedback.applicationStep(false);
        if (instant && appMotion.destination === settingsView) appMotion.cancel();
        var animates = !instant && appMotion.destination === settingsView &&
                       appMotion.returnHome();
        settingsFade.animated = !instant && !animates;
        settings.open = false;
        render();
    }
    function openLegal() {
        legalLoader.active = true;
        legalLoader.item.opened = true;
    }
    function settingsKey(key, back) {
        var slider=settingsView.currentPanel.audioSlider;
        if (!back && !settingsView.transitioning && (slider.consume(key) || (slider.focused && isOk(key)))) return true;
        if (!back && !isOk(key) && key !== Qt.Key_Up && key !== Qt.Key_Down)
            return key === Qt.Key_Left || key === Qt.Key_Right;
        if (settingsView.transitioning) {
            if (!settingsView.pendingKey) settingsView.pendingKey = back ? Qt.Key_Back : key;
            return true;
        }
        var level = settings.stack[settings.stack.length - 1], n = settingsView.page.rows.length;
        if (back) {
            if (settings.stack.length > 1) {
                var parentPage = settings.stack[settings.stack.length - 2].page;
                var disableSaver = parentPage === 'saver' && (level.page === 'saver:selection' || level.parentPage === 'saver') &&
                                   saver.minutes > 0 && !!saver.missingContent(saver.selection);
                if (disableSaver) setPref('saverMinutes', 0);
                settings.stack = settings.stack.slice(0, -1);
                refreshSettings(-1);
                if (disableSaver) {
                    settings.saverDisabledNotice = true;
                    showSaverDisabledNotice();
                }
            } else closeSettings();
        } else if (key === Qt.Key_Up || key === Qt.Key_Down) {
            var step = key === Qt.Key_Up ? -1 : 1;
            var to = level.index + step;
            while (to >= 0 && to < n && (settingsView.page.rows[to].plain || settingsView.page.rows[to].hidden)) to += step;
            if (to >= 0 && to < n) { level.index = to; settingsView.selectRow(to); slider.enter(step<0); }
            else settingsView.currentPanel.scrollReadOnly(step);
        } else if (isOk(key)) {
            var info = settingsView.page.rows[level.index];
            if (!info || info.readOnly || info.hidden) return true;
            if (info.page) {
                if (level.page === 'apps' || level.page === 'lg-apps') level.returnPage = info.page;
                settings.stack = settings.stack.concat([{ page: info.page, index: 0 }]);
                refreshSettings(1);
                if (info.page === 'apps' || info.page.indexOf('app:') === 0) refreshRunning();
            }
            else if (info.choices) {
                settings.stack = settings.stack.concat([{ page: 'choice:' + level.page + ':' + level.index,
                    parentPage: level.page, parentIndex: level.index, choiceOrder: info.choices.slice(),
                    index: Math.max(0, info.choices.indexOf(info.current)) }]);
                refreshSettings(1);
            }
            else if (info.pick) {
                if (info.checked) return true;
                info.pick();
                refreshSettings();
            }
            else if (info.input) nameDialog.edit(info.input.text, info.input.limit, info.input.save,
                                                       info.input.title || info.label, info.note, info.input.numeric);
            else if (info.act) info.act();
        }
        return true;
    }

    // ---- Launch / relaunch ----
    function launchFocus(p) {
        for (var i = 0; p && p.focus && i < apps.length; i++) if (apps[i].id === p.focus) return i;
        return -1;
    }
    function openAt(index) {
        returningToDock = false;
        selected = index; shelfApp = index; page = 0; card = 0; pill = 0;
        armReveal();
        setMode(row(index) > 0 ? 'grid' : 'home');
        render();
    }
    /* SAM and the shell service relaunch tvos-suite with new parameters.
       Home coming back from another app returns to the app you were on; Home pressed while tvos-suite is already in
       front goes to the first app (row 0, column 0). `away`: tvos-suite's window lost focus since the last relaunch
       (an app opened over it); set by the host. */
    readonly property bool lightWall: settingsView.light
    property bool away: false
    function relaunch(p) {
        p = p || {};
        if (wakeScreenSaver()) return;
        backSaverDelay.stop();
        aerialChooser.opened=false;
        if (p.activateType === 'cameraRecents') { presentCameraRecents(p.origin || ''); return; }
        if (p.activateType === 'recents') { openRecentTasks(p.origin || ''); return; }
        if (p.activateType === 'home') {
            if (collapseCenterCamera()) return;
            if (pinControlsActive) dismissPinControls();
        }
        if (recentTasks.visible && p.activateType === 'home') { recentTasks.toHome(); return; }
        if (p.activateType === 'controlCenter') { away=false; toggleControlCenter(); return; }
        // Keep the live glass and video surfaces on their own window until
        // ControlCenterHost.finishDismissal unloads them, then hide it.
        if (externalCenter && !controlCenter.blocking) shellWindow.hide();
        if (p.activateType === 'network') { openNetworkSettings(true); return; }
        if (controlCenter.blocking) controlCenter.dismiss();
        renameAfterMenu = '';
        confirmDialog.dismiss(false);
        closeMenu();
        // webOS can deliver focus and the Home relaunch in either order. Back
        // from a third-party app may deliver focus alone.
        var wasAway = away || returningFromHandoff || (activatedFromAppAt > 0 && Date.now()-activatedFromAppAt < 660 &&
                               (!p.t || Number(p.t) <= activatedFromAppAt+120));
        activatedFromAppAt = 0;
        var returningToMember = wasAway && folderGrid.shown && !p.focus;
        if (!returningToMember) folderGrid.shown = false;
        if (nameDialog.visible) nameDialog.finish(false);
        launchParams = p;
        if (wasAway) handoff.returnCard(p.origin, p.returnFrame);
        away = false;
        if (editing) finishEditing();
        visualEdit = false;
        if (p.activateType === 'settings') { if (!settings.open) openSettings(); return; }
        if (settings.open) {
            if (!wasAway && !p.focus && appMotion.destination === settingsView) { closeSettings(); return; }
            closeSettings(true);
        }
        if (appMotion.phase === 'closing') return;
        var f = launchFocus(p);
        if (!returningToMember) openAt(f >= 0 ? f : wasAway ? selected : 0);
    }

    // ---- Input ----
    function isOk(key) { return key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Select; }
    // LG's remote sends its own Back code (WebOS.Key_webOS_Back, passed in by main.qml) once the window takes Back.
    property var backKeys: []
    function isBack(key) { return key === Qt.Key_Escape || key === Qt.Key_Back || key === Qt.Key_Backspace || backKeys.indexOf(key) >= 0; }

    property double lastMove: 0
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
            var app = home.contextApp();
            if (!home.menuApp || home.menuApp.id !== appId || !app || app.id !== appId) { stop(); return; }
            if (okGap.running || !appMenu.shown || Date.now() - home.selectStarted < 1500) return;
            stop();
            home.closeMenu();
            if (folderGrid.shown) folderGrid.startEditing(); else home.startEditing();
        }
    }
    property bool okDown: false
    property bool okSuppress: false
    Timer {
        id: holdTimer
        interval: home.longPressMs
        onTriggered: {
            if (!home.okDown || confirmDialog.active) return;
            home.okDown = false;
            home.okSuppress = true;
            home.openAppMenu();
            if (home.menuApp) dragHold.arm(home.menuApp.id);
            home.pressTarget = '';
        }
    }
    Timer {
        id: okGap
        interval: 70
        onTriggered: {
            holdTimer.stop(); dragHold.stop();
            // A service reply can open a modal between key-down and this delayed key-up.
            if (confirmDialog.active) {
                home.okDown = false; home.okSuppress = false; home.pressTarget = '';
                if (settings.open) settingsView.releaseRow();
                return;
            }
            if (home.okSuppress) {
                home.okSuppress = false;
                if (settings.open && settingsView.releaseRow()) home.settingsKey(Qt.Key_Return, false);
                return;
            }
            if (home.okDown) { home.okDown = false; home.pressTarget = ''; if (folderGrid.shown) folderGrid.activate(); else home.press(); }
        }
    }

    function externalCenterKey(key, repeat, released) {
        if (pinControlsActive) { pinnedCamera.key(key,isBack(key),isOk(key),repeat,released); return; }
        controlCenter.navigate(key, isBack(key), isOk(key), repeat, released);
    }
    property string companionAddress
    property Item companionModalSurface
    readonly property bool companionPairingActive: homePairing.visible
    property string companionCameraId
    readonly property var companionSettings: companion.settings || ({enabled:true, discovery:true, port:47990, paired:false})
    property double clockTime: Date.now()
    // HA publishes the next occurrence of each event, not necessarily on the same day.
    function nextSolarEvent(value, fallbackHour, now) {
        if (typeof value === "number" && value > now && value - now <= 26*3600000) return value;
        var fallback = new Date(now);
        fallback.setHours(fallbackHour, 0, 0, 0);
        if (fallback.getTime() <= now) fallback.setDate(fallback.getDate()+1);
        return fallback.getTime();
    }
    readonly property bool daylight: nextSolarEvent(companion.environment.sunset, 19, clockTime) <
                                     nextSolarEvent(companion.environment.sunrise, 7, clockTime)
    readonly property string sceneEnvironment: JSON.stringify({
        daylight: daylight, south: companion.environment.hemisphere === 'south',
        weather: typeof companion.environment.weather === 'string' ? companion.environment.weather : ''
    })
    readonly property bool companionSettingsReady: !!companion.settings
    onCompanionSettingsChanged: if (!companionSettings.paired) { cameraSnapshots = ({}); offlineCameras = ({}); }
    property bool companionSaving: false
    property bool privacySaving: false
    property bool previewPrivacy: false
    readonly property bool privacyEnabled: onTv && !previewReturn ? !!companionSettings.privacyEnabled : previewPrivacy
    Timer {
        id: previewPrivacySave
        interval: 800
        onTriggered: {
            home.previewPrivacy = !home.previewPrivacy;
            home.privacySaving = false;
            home.refreshCompanionSettings();
        }
    }
    function togglePrivacy() {
        if (privacySaving) return;
        if (!onTv || previewReturn) {
            privacySaving = true;
            previewPrivacySave.start();
            refreshCompanionSettings();
            return;
        }
        if (!companion.address || !companionSettingsReady) {
            confirmDialog.alert(Ui.text("Reduce Tracking"), Ui.text("The setting could not be saved."));
            return;
        }
        privacySaving = true;
        refreshCompanionSettings();
        companion.request("/ui/privacy", {enabled: !privacyEnabled}, function(reply) {
            privacySaving = false;
            if (reply) companion.settings = reply.settings;
            refreshCompanionSettings();
            if (!reply) confirmDialog.alert(Ui.text("Reduce Tracking"), Ui.text("The setting could not be saved."));
        });
    }
    readonly property var companionCameras: companionEntities(true)
    property var previewCameras: []
    readonly property var viewerCameras: companionCameras.concat(previewCameras).slice(0,9)
    readonly property Item cameraBackground: underlying
    function cameraFocusSound(x) {
        if (!navigationFeedback.silent && navigationFeedback.player)
            navigationFeedback.focusSound("focus_change_small", x);
    }
    readonly property var companionScenes: companionEntities(false)
    readonly property bool companionHomeAvailable: viewerCameras.length + companionScenes.length > 0
    onCompanionHomeAvailableChanged: if (!companionHomeAvailable) cameraPinned = false
    readonly property var companionCamera: viewerCameras.filter(function(camera) {
        return camera.id === home.companionCameraId;
    })[0] || viewerCameras[0] || null
    readonly property bool hasHomeCamera: !!companionCamera
    readonly property string cameraSnapshotId: companionCamera && !companionCamera.preview ? companionCamera.id : ""
    property var cameraSnapshots: ({})
    property var offlineCameras: ({})
    function setCameraOffline(id, offline) {
        if (!id || !!offlineCameras[id] === offline) return;
        var flags = Object.assign({},offlineCameras);
        if (offline) flags[id]=true;
        else delete flags[id];
        offlineCameras=flags;
        if (!offline) return;
        var snapshots=Object.assign({},cameraSnapshots);
        delete snapshots[id];
        cameraSnapshots=snapshots;
        if (pinnedId===id) pinnedStill=null;
        companion.cameraSnapshot(id,{clear:true});
    }
    readonly property var cameraSnapshot: companionCamera && companionCamera.preview ?
        companionCamera.snapshot : cameraSnapshots[cameraSnapshotId] || ({})
    onCameraSnapshotIdChanged: if (controlCenter.item && controlCenter.item.cameraInUse) refreshCameraSnapshot()
    function storeCameraSnapshot(id, result) {
        if (offlineCameras[id] || !result || !result.timestamp ||
            !companionCameras.some(function(camera) { return camera.id === id; })) return;
        var old = cameraSnapshots[id];
        if (old && old.timestamp >= result.timestamp) return;
        var updated = Object.assign({}, cameraSnapshots);
        updated[id] = result;
        cameraSnapshots = updated;
    }
    function fetchCameraSnapshot(id, refresh) {
        if (!id || offlineCameras[id]) return;
        companion.cameraSnapshot(id, refresh ? {} : null, function(result) { home.storeCameraSnapshot(id, result); });
    }
    function refreshCameraSnapshot() {
        var id = cameraSnapshotId;
        if (!id || offlineCameras[id]) return;
        companion.cameraSnapshot(id, null, function(result) {
            home.storeCameraSnapshot(id, result);
            if (result && !result.timestamp && id === home.cameraSnapshotId &&
                controlCenter.item && controlCenter.item.cameraInUse &&
                !(cameraFeedLoader && cameraFeedLoader.item && cameraFeedLoader.item.hasFrame)) home.fetchCameraSnapshot(id, true);
        });
    }
    property var fallbackCameraStream: prefs.homeCameraStream || ""
    property url fallbackCameraImage: prefs.homeCameraImage || ""
    readonly property var cameraStream: companionCamera ? companionCamera.stream : companion.catalog ? "" : fallbackCameraStream

    function companionEntities(camera) {
        if (!companionSettings.enabled || !companionSettings.paired || !companion.catalog) return [];
        var items = camera ? companion.catalog.cameras : companion.catalog.scenes;
        var saved = prefs.homeEntityAppearance || ({});
        var online = companionSettings.connected !== false;
        return items.map(function(entity) { return HomeAppearance.style(entity, saved, camera, online); });
    }
    function updateCompanionEntity(id, key, value) {
        var all = Object.assign({}, prefs.homeEntityAppearance || {});
        var entry = Object.assign({}, all[id] || {});
        if (value) entry[key] = value;
        else delete entry[key];
        if (Object.keys(entry).length) all[id] = entry;
        else delete all[id];
        setPref("homeEntityAppearance", all);
        refreshCompanionSettings();
    }
    function refreshCompanionSettings() {
        if (!settings.open || !settings.stack.length) return;
        var current = settings.stack[settings.stack.length-1];
        if (current.page === "preferences" || current.page.indexOf("companion-") === 0 ||
            (current.parentPage || "").indexOf("companion-") === 0) refreshSettings();
    }
    function changeCompanionSetting(field, value) {
        if (companionSaving || !companionSettingsReady) return;
        companionSaving = true;
        companion.configure(field, value, finishCompanionChange);
    }
    function finishCompanionChange(success, error) {
        companionSaving = false;
        refreshCompanionSettings();
        if (!success) confirmDialog.alert(Ui.text("Unable to Update Home Assistant"),
            Ui.text(error === "port_unavailable" ? "This port is unavailable. Choose a different port." :
                    "The setting could not be saved."));
    }
    function toggleCompanion() {
        if (!companionSettingsReady || companionSaving) return;
        if (companionSettings.enabled && companionSettings.paired) {
            confirmDialog.prepare(Ui.text("Turn Off Home Assistant Integration?"),
                Ui.text("This will clear the pairing and disable Home controls."),
                Ui.text("Turn Off"), "destructive", function () { changeCompanionSetting("enabled", false); });
            confirmDialog.present(false);
        } else changeCompanionSetting("enabled", !companionSettings.enabled);
    }
    function askUnpairCompanion() {
        if (!companionSettings.paired || companionSaving) return;
        confirmDialog.prepare(Ui.text("Unpair?"),
            Ui.text("Home controls will be unavailable until you pair this device again."),
            Ui.text("Unpair"), "destructive", function () {
                if (!companionSettings.paired || companionSaving) return;
                companionSaving = true;
                companion.unpair(finishCompanionChange);
            });
        confirmDialog.present(false);
    }
    function editCompanionPort() {
        nameDialog.edit(String(companionSettings.port), 5, changeCompanionPort, Ui.text("Port"), "", true);
    }
    function changeCompanionPort(text) {
        var port = Number(text);
        if (port === companionSettings.port) return;
        if (!/^[0-9]{1,5}$/.test(text) || port < 1024 || port > 65535) {
            confirmDialog.alert(Ui.text("Invalid Port"), Ui.text("Enter a number from 1024 to 65535."));
            return;
        }
        changeCompanionSetting("port", port);
    }
    function cycleCompanionCamera(direction) {
        if (viewerCameras.length < 2) return;
        var index = viewerCameras.indexOf(companionCamera);
        companionCameraId = viewerCameras[(index + direction + viewerCameras.length) % viewerCameras.length].id;
    }

    CompanionClient {
        id: companion
        visibleNotice: passive.noticeId
        noticeMode: passive.expanded ? "full" : passive.canExpand ? "door" : "text"
        address: home.companionAddress
        onDoorbell: home.ringDoorbell(event, true)
        onDoorbellRenew: if (!home.watchingDoorbell(event.cameraId)) passive.renewDoorbell(event)
        onNotification: passive.presentCompanion(event)
        onSettingsChanged: Qt.callLater(home.refreshCompanionSettings)
        onCatalogChanged: Qt.callLater(home.refreshCompanionSettings)
    }
    CompanionPairing {
        id: homePairing
        parent: home.companionModalSurface || home
        anchors.fill: parent
        z: 150
        scene: home.away ? null : underlying
        returnFocus: parent === home ? home : home.externalCenter ? home.shellWindow.controls : null
        challenge: companion.pairing
        isBack: function(key) { return home.isBack(key); }
        onCancelled: companion.cancel()
    }
    property url cameraPlayer: Qt.resolvedUrl("../controlcenter/CameraVideo.qml")
    property string cameraName: companionCamera ? companionCamera.title : prefs.homeCameraName || Ui.text("Front Door")
    readonly property url cameraImage: companionCamera ? cameraSnapshot.url || "" : companion.catalog ? "" : fallbackCameraImage
    readonly property bool controlCenterOpen: controlCenter.opened
    function pinDoorbell(id, still) {
        companionCameraId = id;
        pinnedId = id;
        pinnedStill = still;
        cameraPinned = true;
    }
    function toggleCameraAccessory(device, id) {
        if (device && device.preview) device.toggle(id);
        else if (device) companion.toggleAccessory(device.id, id);
    }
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
    readonly property bool cameraPiPEnabled: remoteButton("home").enabled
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
    function prepareExternalCenter() { controlCenter.active=true; }
    function discardPreparedCenter() {
        if (!controlCenter.blocking) controlCenter.active=false;
        pinReturnOrigin=Qt.rect(0,0,0,0);
    }
    function showExternalCenter() { controlCenter.open(); }
    function toggleControlCenter() {
        if (controlCenter.opened) {
            if (!collapseCenterCamera()) controlCenter.dismiss();
            return;
        }
        if (pinControlsActive) dismissPinControls();
        if (externalCenter && shellWindow.waitingForFrame) { shellWindow.hide(); return; }
        if (nameDialog.visible) return;
        holdTimer.stop(); dragHold.stop(); okGap.stop();
        okDown=false; okSuppress=false; pressTarget='';
        // Capture the current status position before the overlay conceals it.
        centerAvatarOrigin = Qt.rect(0,0,0,0);
        if (!away && statusShown && !noticeOwnsSlot && status.visible && statusReveal.visible) {
            var origin = passiveAvatar.mapToItem(home,0,0);
            var edge = passiveAvatar.mapToItem(home,passiveAvatar.width,passiveAvatar.height);
            centerAvatarOrigin = Qt.rect(origin.x,origin.y,edge.x-origin.x,edge.y-origin.y);
        }
        if (previewReturn && shellWindow && shellWindow.useSampler) { shellWindow.present(); return; }
        controlCenter.open();
        home.forceActiveFocus();
    }
    property alias previewTasks: handoff.previewTasks
    AppHandoff { id: handoff; home: homeRootRef; transition: appMotion; switcher: recentTasks }
    property var remoteButtons: Store.get('remoteButtons',{}) || ({})
    readonly property var remoteActions: ['none','home','recents','center','quick','settings']
    function remoteButton(button) {
        var defaults=button==='home' ? {enabled:true,single:'home',long:'center',double:'recents'} :
                                       {enabled:true,single:'quick',long:'settings',double:'none'};
        return Object.assign(defaults, remoteButtons[button] || {});
    }
    function configureButton(button,field,value) {
        var next=Object.assign({},remoteButtons), item=remoteButton(button);
        item[field]=value; next[button]=item;
        Store.set('remoteButtons',next); remoteButtons=next; refreshSettings();
    }
    function remoteActionLabel(action) {
        return Ui.text(({none:'No Action',home:'Go to Home Screen',recents:'Open App Switcher',center:'Open Control Center',quick:'Open Quick Settings',settings:'Open System Settings'})[action]);
    }
    function previewGesture(button,gesture) {
        if (button==='home' && gesture==='single' && (passive.toggleCamera() || activatePinControls())) return;
        var config=remoteButton(button);
        var action=config.enabled ? config[gesture] : button==='home' && gesture==='single' ? 'home' : 'none';
        if (action==='home') singleHome();
        else if (action==='recents') openRecentTasks(away && appMotion.app ? appMotion.app.id : '');
        else if (action==='center') toggleControlCenter();
        else if (action==='settings') openTvSettings();
        else if (action==='quick') launchTarget(Ui.text('Quick Settings'),{id:'com.webos.app.quicksettings'});
    }
    property bool homePressed: false
    property bool homeLong: false
    property bool homeSecond: false
    Timer { id: centerHold; interval: 550; onTriggered: { home.homeLong=true; home.previewGesture(home.gestureButton,'long'); } }
    Timer { id: homeTap; interval: 260; onTriggered: home.previewGesture(home.gestureButton,'single') }
    property string gestureButton: "home"
    function homeDown(button) {
        button=button || "home";
        if (button==="home" && passive.canExpand) {
            cancelHomeGesture();
            passive.toggleCamera();
            return;
        }
        if (button!==gestureButton) { cancelHomeGesture(); gestureButton=button; }
        if (homePressed) return;
        homePressed=true; homeLong=false; homeSecond=homeTap.running;
        homeTap.stop(); centerHold.restart();
    }
    function homeUp() {
        if (!homePressed) return;
        homePressed=false; centerHold.stop();
        if (!homeLong) {
            if (homeSecond) previewGesture(gestureButton,'double');
            else homeTap.restart();
        }
        homeSecond=false; homeLong=false;
    }
    function cancelHomeGesture() {
        homeTap.stop(); centerHold.stop(); homePressed=false; homeSecond=false; homeLong=false;
    }
    function singleHome() {
        if (collapseCenterCamera()) return;
        if (controlCenter.opened) { controlCenter.dismiss(); return; }
        if (recentTasks.visible) { recentTasks.toHome(); return; }
        relaunch({activateType:'home',t:Date.now()});
    }
    function dismissCenterForTasks() {
        if (controlCenter.opened) controlCenter.dismiss();
        if (externalCenter && !controlCenter.blocking) shellWindow.hide();
        if (pinControlsActive) dismissPinControls();
    }
    function collapseCenterCamera() {
        if (!controlCenter.opened || !centerCameraExpanded) return false;
        controlCenter.item.closeCamera();
        return true;
    }
    function dispatchCameraRemote(kind,origin) {
        if (kind==='pin') { activatePinControls(); return; }
        if (kind==='home' && collapseCenterCamera()) return;
        if (kind==='recents' && controlCenter.opened && centerCameraExpanded) {
            openRecentTasks(origin);
            return;
        }
        if (kind==='center') toggleControlCenter();
        else call('luna://com.webos.applicationManager/launch',
                  {id:appId,params:{activateType:kind,origin:origin,t:Date.now()}});
    }
    function openRecentTasks(origin) {
        if (controlCenter.opened && centerCameraExpanded) {
            if (!cameraRecentsRequest) cameraRecentsRequest={origin:origin,external:externalCenter};
            collapseCenterCamera();
        } else handoff.openRecentTasks(origin);
    }
    function presentCameraRecents(origin) {
        if (recentTasks.visible) dismissCenterForTasks();
        else handoff.openRecentTasks(origin);
    }
    function recentCoverReleased() { handoff.recentCoverReleased(); }
    RecentTasks {
        id: recentTasks; anchors.fill: parent; z: 95; homeId: home.appId
        scale: saver.origin === 'surface' ? saver.backdropZoom : 1
        onDismissRequested: handoff.dismissTask(entry)
        onResumeRequested: handoff.resumeTask(entry)
        onExpansionFinished: handoff.finishTaskExpansion(entry)
        homeScene: menuScene
        settingsScene: settingsView
        ground: backdrop.appearanceGround
        lightAppearance: settingsView.light
    }
    readonly property var homeRootRef: home
    function noticeKey(id, key, repeat) {
        if (id && id !== passive.noticeId) return false;
        if (isBack(key) && passive.showing) {
            if (!repeat) passive.dismissNotice();
            return true;
        }
        if (key === Qt.Key_Home && passive.canExpand) {
            if (!repeat) homeDown();
            return true;
        }
        if (!passive.expanded) return false;
        passive.cameraKey(key, isOk(key), repeat);
        return true;
    }
    readonly property bool doorbellExpanded: passive.expanded
    function centerPress(key, repeat) {
        if (noticeKey("", key, repeat)) return true;
        if (saverWakeKey === key && repeat) return true;
        if (saver.playing) {
            if (!repeat) { saverWakeKey = key; wakeScreenSaver(); }
            return true;
        }
        if (!isBack(key)) backSaverDelay.stop();
        if (key===Qt.Key_Home || (previewReturn && key===Qt.Key_F1)) {
            if (!repeat) homeDown(key===Qt.Key_F1 ? 'settings' : 'home');
            return true;
        }
        if (pinControlsActive) { externalCenterKey(key,repeat,false); return true; }
        if (previewReturn && shellWindow && (away || externalCenter)) {
            if (key===Qt.Key_F2) { if (!repeat) toggleControlCenter(); return true; }
            if (externalCenter) {
                if (shellWindow.waitingForFrame) {
                    if (isBack(key) && !repeat) shellWindow.hide();
                } else {
                    shellWindow.prioritizeInput();
                    externalCenterKey(key,repeat);
                }
                return true;
            }
        }
        if (controlCenter.blocking && (appMotion.drawsCard || recentTasks.visible)) {
            controlCenter.navigate(key,isBack(key),isOk(key),repeat); return true;
        }
        if (recentTasks.visible && !controlCenter.blocking) {
            recentTasks.key(key, isBack(key), isOk(key), repeat); return true;
        }
        if (handoff.handleTransitionKey(isBack(key), isOk(key), key === Qt.Key_Home, repeat)) return true;
        saver.activity();
        if (aerialChooser.blocking && !controlCenter.blocking && !confirmDialog.active && key!==Qt.Key_F2 && key!==Qt.Key_Home) {
            aerialChooser.key(key,isBack(key),isOk(key),repeat);
            saverWakeKey=key;
            return true;
        }
        if (key === Qt.Key_F2) { if (!repeat) toggleControlCenter(); return true; }
        if (!controlCenter.blocking) return false;
        controlCenter.navigate(key, isBack(key), isOk(key), repeat);
        return true;
    }
    function centerRelease(key, repeat) {
        if (passive.expanded) return true;
        if (saverWakeKey===key) {
            if (!repeat) {
                saverWakeKey=0;
                if (isOk(key) && aerialChooser.opened && !controlCenter.blocking && !confirmDialog.active) aerialChooser.release();
            }
            return true;
        }
        if (saver.playing) return true;
        if (key===Qt.Key_Home || (previewReturn && key===Qt.Key_F1)) { if (!repeat) homeUp(); return true; }
        if (pinControlsActive) { externalCenterKey(key,repeat,true); return true; }
        if (controlCenter.blocking) {
            if (isOk(key) && !repeat) {
                if (externalCenter) shellWindow.prioritizeInput();
                controlCenter.navigate(key, false, true, false, true);
            }
            return true;
        }
        if (recentTasks.visible) return true;
        if (appMotion.drawsCard) {
            if (isOk(key) && !repeat) { holdTimer.stop(); okGap.stop(); okDown = false; okSuppress = false; }
            return true;
        }
        return key === Qt.Key_F2 || controlCenter.blocking;
    }
    Keys.onPressed: event.accepted = centerPress(event.key,event.isAutoRepeat) || nameDialog.visible || keyDown(event.key,event.isAutoRepeat)
    Keys.onReleased: event.accepted = centerRelease(event.key,event.isAutoRepeat) || nameDialog.visible || keyUp(event.key,event.isAutoRepeat)

    function keyDown(key, repeat) {
        touchEditTimer();
        var back = isBack(key), handled = true;
        if (renameAfterMenu) {
            if (back) renameAfterMenu = '';
            return true;
        }
        if (confirmDialog.blocking) {
            if (back) confirmDialog.dismiss(false);
            else if (isOk(key)) {
                if (okGap.running) okGap.stop();
                else if (!repeat && !okDown && !okSuppress) {
                    okSuppress = true;
                    if (confirmDialog.shown) confirmDialog.dismiss(true);
                }
            } else confirmDialog.navigate(key);
            return true;
        }
        if (confirmDialog.active) return true;
        if (legalLoader.item && legalLoader.visible) {
            if (back) legalLoader.item.opened = false;
            else if (key === Qt.Key_Up || key === Qt.Key_Down)
                legalLoader.item.advance(key === Qt.Key_Down ? 1 : -1);
            return true;
        }
        if (restoringMenuFocus) {
            if (appMenu.visible || repeat) return true;
            menuFocusDelay.stop();
            restoringMenuFocus = false;
        }
        if (appMenu.shown) {
            if (isOk(key)) {
                if (okGap.running) okGap.stop();
                else if (!okSuppress && !repeat && !okDown) { okSuppress = true; menuActivate(); }
            } else { dragHold.stop(); menuKey(key, back); }
            return true;
        }
        if (folderGrid.blocking && !settings.open) {
            if (!folderGrid.canNavigate && !back) return true;
            if (isOk(key)) {
                if (okGap.running) { okGap.stop(); return true; }
                if (!repeat && !okSuppress && !okDown) {
                    if (folderGrid.editing) { okSuppress = true; folderGrid.finishEditing(); }
                    else {
                        okDown = true; selectStarted = Date.now();
                        if (folderGrid.selected >= 0) { pressTarget = 'held'; holdTimer.restart(); }
                    }
                }
            } else if (back) {
                holdTimer.stop(); okDown = false; pressTarget = '';
                if (folderGrid.editing) folderGrid.finishEditing(); else folderGrid.shown = false;
            }
            else folderGrid.navigate(key);
            return true;
        }
        pointerLive = false;
        if (!settings.open && !appMenu.shown && visualEdit) {
            if (isOk(key)) {
                if (okGap.running) { okGap.stop(); return true; }  // a repeat pair: still held
                if (repeat || okSuppress) return true;
                okSuppress = true;
                if (editing) finishEditing();
                else chooseEditApp(selected);
                return true;
            }
            if (back) {
                if (editing) finishEditing();
                visualEdit = false;
                render();
                return true;
            }
            if (repeat && Date.now() - lastMove < repeatMs) return true;
            if (editing) editKey(key, false);
            else if (key === Qt.Key_Left) move(-1, 0);
            else if (key === Qt.Key_Right) move(1, 0);
            else if (key === Qt.Key_Up) move(0, -1);
            else if (key === Qt.Key_Down) move(0, 1);
            lastMove = Date.now();
            return true;
        }
        if (isOk(key)) {
            if (okGap.running) { okGap.stop(); return true; }      // a repeat pair: still held
            if (okSuppress || repeat || okDown) return true;
            if (settings.open) {
                okSuppress = true;
                if (settingsView.transitioning) settingsKey(key, false);
                else if (!settingsView.currentPanel.audioSlider.focused) settingsView.holdRow();
                return true;
            }
            if (editing) { okSuppress = true; finishEditing(); return true; }
            okDown = true;
            if (mode !== 'shelf') { selectStarted = Date.now(); pressTarget = 'held'; holdTimer.restart(); }
            return true;
        }
        if (settings.open) {
            if (repeat && (back || settingsView.transitioning)) return true;
            return settingsKey(key, back);
        }
        if (repeat && Date.now() - lastMove < repeatMs) return true;
        if (editing) handled = editKey(key, back);
        else if (mode === 'shelf') handled = shelfKey(key, back);
        else if (back) {
            if (!repeat && firstHomeApp >= 0) {
                if (selected !== firstHomeApp || mode !== 'home') focusTile(firstHomeApp, 0, row(selected) > 0 ? -1 : 0);
                else if (canArmBackSaver && !backSaverDelay.running) backSaverDelay.start();
            }
        } else handled = gridKey(key);
        if (handled) lastMove = Date.now();
        else console.log('tvos-suite: unhandled key', key);
        return handled;
    }
    function keyUp(key, repeat) {
        if (!isOk(key)) return false;
        okGap.restart();
        return true;
    }

    // ---- App menu (hold OK on an app): Quit App (if running), Edit Home Screen, Delete App ----
    property var menuApp: null
    property bool restoringMenuFocus: false
    Timer {
        id: menuFocusDelay
        interval: 650
        onTriggered: home.restoringMenuFocus = false
    }
    function deletable(app) {
        var info = installed && installed[app.id];
        return !!info && !app.builtin && !info.systemApp && app.id.indexOf('com.webos.') !== 0 && app.id !== 'airplay';
    }
    function contextApp() { return folderGrid.shown ? folderGrid.members[folderGrid.selected] : apps[selected]; }
    function openAppMenu() {
        var app = contextApp();
        if (!app || app.gap || confirmDialog.blocking) return;
        menuApp = app;
        call('luna://com.webos.applicationManager/running', {}, function (r) {
            if (menuApp !== app) return;
            var running = ((r && r.running) || []).some(function (a) { return a.id === app.id; });
            var rows = [];
            if (running && !app.builtin) rows.push({ id: 'quit', label: Ui.text('Quit App'), glyph: 'quit' });
            rows.push({ id: 'edit', label: Ui.text('Edit Home Screen'), glyph: 'edit' });
            if (app.folder) {
                rows.push({ id: 'rename', label: Ui.text('Rename Folder'), glyph: 'pencil' });
            } else {
                rows.push({ id: 'move', label: Ui.text('Move to…') });
            }
            if (onTv && app.id === Cat.SETTINGS_ID) rows.push({ id: 'launcher', label: Ui.text('Launcher Settings'), glyph: 'system' });
            if (deletable(app)) rows.push({ id: 'delete', label: Ui.text('Delete App'), glyph: 'delete', red: true });
            showMenu(rows);
        });
    }
    function showMenu(rows) {
        appMenu.rows = rows;
        appMenu.index = 0;
        var t = folderGrid.shown ? folderGrid.tileAt(folderGrid.selected) : tileAt(selected);
        var p = t ? t.mapToItem(home, t.width / 2, t.height / 2) : Qt.point(960, 540);
        var edge = tileW * 1.188 / 2, gap = 34;
        var onRight = folderGrid.shown ? p.x + edge + gap + appMenu.width <= width - 24 : selected % cols < cols / 2;
        var left = onRight ? p.x + edge + gap : p.x - edge - gap - appMenu.width;
        var tileTop = p.y - 75 * 1.188;
        var bottomInset = !folderGrid.shown && row(selected) === 0 ? 82 : 24;
        var top = Math.max(24, Math.min(height - bottomInset - appMenu.height, tileTop));
        // Projection of the leading menu row back toward the upper tile edge at 1080p.
        var pivotX = p.x + (onRight ? 1 : -1) * (edge - 36);
        appMenu.place(left, top, pivotX, tileTop + 36);
    }
    function closeMenu(restoreFocus) {
        menuFocusDelay.stop();
        restoringMenuFocus = !!restoreFocus && appMenu.shown;
        folderMenu.shown = false;
        appMenu.shown = false;
        menuApp = null;
        if (restoringMenuFocus && !appMenu.visible) menuFocusDelay.restart();
    }
    function menuKey(key, back) {
        if (folderMenu.shown) {
            if (back || key === Qt.Key_Left) folderMenu.shown = false;
            else if (key === Qt.Key_Up) folderMenu.index = Math.max(0, folderMenu.index - 1);
            else if (key === Qt.Key_Down) folderMenu.index = Math.min(folderMenu.rows.length - 1, folderMenu.index + 1);
            return true;
        }
        if (back) { closeMenu(true); return true; }
        if (key === Qt.Key_Right && appMenu.rows[appMenu.index].id === 'move') { menuActivate(); return true; }
        if (key === Qt.Key_Up) appMenu.index = Math.max(0, appMenu.index - 1);
        else if (key === Qt.Key_Down) appMenu.index = Math.min(appMenu.rows.length - 1, appMenu.index + 1);
        return true;
    }
    function menuActivate() {
        var row = appMenu.rows[appMenu.index], app = menuApp;
        if (!row || !app) return closeMenu();
        if (folderMenu.shown) {
            var target = folderMenu.rows[folderMenu.index].id;
            closeMenu(); moveToFolder(app, target);
        } else if (row.id === 'move') {
            var destinations = (prefs.folders || []).filter(function (f) {
                return !folderGrid.shown || f.id !== folderGrid.folderId;
            }).map(function (f) { return { id: f.id, label: f.name }; });
            if (folderGrid.shown) destinations.push({ id: '', label: Ui.text('Home Screen') });
            else destinations.unshift({ id: 'new', label: Ui.text('New Folder') });
            folderMenu.rows = destinations;
            folderMenu.index = 0;
            var overlap = appMenu.width * 0.09;
            var side = appMenu.x + appMenu.width - overlap;
            var x = Math.min(side, width - 24 - folderMenu.width);
            var rowY = appMenu.y + appMenu.verticalPad + (Math.min(9, appMenu.index) + 0.5) * appMenu.rowH;
            var y = Math.max(24, Math.min(height - folderMenu.height - 96, rowY + 3 - folderMenu.verticalPad - folderMenu.rowH / 2));
            folderMenu.place(x, y, appMenu.x + appMenu.width - appMenu.pad - 18, rowY);
        } else if (row.id === 'rename') {
            renameAfterMenu = app.id;
            closeMenu();
            openFolderForRenameWhenReady();
        } else if (row.id === 'launcher') {
            closeMenu();
            openSettings();
        } else if (row.id === 'edit') {
            closeMenu();
            if (folderGrid.shown) folderGrid.startEditing(); else startEditing();
        } else if (row.id === 'delete' || row.id === 'quit') {
            if (row.id === 'quit') askQuit(app, true); else askDelete(app, true);
            closeMenu();
            if (!appMenu.visible) confirmDialog.present(true);
        } else closeMenu();
    }
    function askDelete(app, afterMenu) {
        confirmDialog.prepare(Ui.text('Delete “%1”?', Ui.appName(app)),
                              Ui.text('Deleting this app will also delete its data.'),
                              Ui.text('Delete'), 'destructive', function () {
            deleteApp(app);
            if (settings.open) {
                settings.stack = settings.stack.slice(0, -1);
                refreshSettings();
            }
        });
        if (!afterMenu) confirmDialog.present(false);
    }
    property var removalRequests: ({})
    property var fadingRemovals: ({})
    property var pendingInventory: null

    function deleteApp(app) {
        var info = installed && installed[app.id];
        if (!info || !deletable(app) || removalRequests[app.id]) return;
        var request = { name: Ui.appName(app), deadline: Date.now() + 15000 };
        removalRequests[app.id] = request;
        appsRefresh.start();
        var dev = (info.folderPath || '').indexOf('/media/developer/') === 0;
        call(dev ? 'luna://com.webos.appInstallService/dev/remove' : 'luna://com.webos.appInstallService/remove', { id: app.id }, function (r) {
            if (removalRequests[app.id] !== request) return;
            if (!r || r.returnValue !== true) {
                delete removalRequests[app.id];
                reportFailure(Ui.text('Unable to Delete “%1”', request.name), r);
            } else readApps();
        });
    }
    // An installer acknowledgement is not an inventory change. Animate only confirmed removals.
    function receiveInventory(map) {
        var fading = {}, newFade = false;
        Object.keys(removalRequests).forEach(function (id) {
            if (!map[id] && installed && installed[id]) {
                fading[id] = true;
                if (!fadingRemovals[id]) newFade = true;
            }
        });
        if (Object.keys(fading).length) {
            pendingInventory = map;
            fadingRemovals = fading;
            if (newFade) removalFinish.restart();
        } else {
            removalFinish.stop();
            pendingInventory = null;
            fadingRemovals = {};
            installed = map;
            updateApps();
        }
    }
    Timer {
        id: removalFinish; interval: FocusMotion.tileExitMs
        onTriggered: {
            Object.keys(home.fadingRemovals).forEach(function (id) { delete home.removalRequests[id]; });
            home.installed = home.pendingInventory;
            home.pendingInventory = null;
            if (home.pendingMove) home.finishFolderMove(); else home.updateApps(true);
            home.fadingRemovals = {};
        }
    }
    Timer {
        id: appsRefresh; interval: 850; repeat: true
        onTriggered: {
            var requests = home.removalRequests;
            Object.keys(requests).forEach(function (id) {
                if (Date.now() >= requests[id].deadline && !home.fadingRemovals[id]) {
                    confirmDialog.alert(Ui.text('Unable to Confirm Removal of “%1”', requests[id].name),
                                        Ui.text('The TV hasn’t confirmed that the app was deleted.'));
                    delete requests[id];
                }
            });
            if (Object.keys(requests).length) home.readApps();
            else stop();
        }
    }

    // ---- Timers ----
    Timer { id: revealTimer; interval: 0; property int index: -1; onTriggered: home.reveal(index) }
    Timer {
        interval: home.carouselMs; repeat: true
        running: home.mode === 'home' && !home.editing && !settings.open && !home.returningToDock &&
                 home.selected === home.shelfApp && home.style === 'row' &&
                 !!home.shownScene && home.shownScene.item && home.shownScene.item.shape === 'inset' &&
                 home.itemsOf(home.shelfApp).length > 1
        onTriggered: {
            home.card = (home.card + 1) % home.itemsOf(home.shelfApp).length;
            home.render();
        }
    }
    Timer {
        id: carouselTimer
        property string heldPage: ''
        property double deadline: 0
        onTriggered: {
            var remaining = deadline - Date.now();
            if (remaining > 0 && remaining <= home.carouselMs) {
                interval = Math.min(500, remaining);
                restart();
            } else home.turnPage(1, true);
        }
    }
    Timer {
        id: dockDwell
        interval: 16; repeat: true
        property double seatedAt: 0
        running: home.returningToDock && home.dockSeated && home.mode === 'home'
        onRunningChanged: if (running) seatedAt = Date.now()
        onTriggered: {
            var elapsed = Date.now() - seatedAt;
            if (elapsed >= 0 && elapsed < 380) return;
            home.returningToDock = false;
            if (home.shelfApp !== home.selected) {
                home.commitShelf();
            } else { home.showReadyPicture(home.selected); home.render(); }
        }
    }
    Timer {
        id: shelfTimer
        interval: home.shelfDwellMs
        onTriggered: home.commitShelf()
    }

    // ==================================================================================================================
    // Scene

    // Control Center samples these siblings together. Give reparented overlays an
    // explicit paint order so the surface they sample also stays behind them for hit testing.
    Item {
        id: underlying; anchors.fill: parent; enabled: !controlCenter.blocking && !appMotion.drawsCard
        scale: appMotion.homeZoom * (saver.origin === 'settings' ||
                             (saver.origin === 'surface' && !recentTasks.visible) ? saver.backdropZoom : 1)
    }
    Item {
        id: menuScene
        parent: underlying
        anchors.fill: parent
        visible: !settings.open || appMotion.localCard
        Item {
            id: launcherScene; anchors.fill: parent
            Item { id: homeScene; anchors.fill: parent; enabled: !folderGrid.blocking && !home.renameAfterMenu }
            Item { id: folderLayer; anchors.fill: parent; z: 1 }
        }
        Item { id: appLaunchFrost; anchors.fill: parent; z: 0.5 }
        MouseArea {
            anchors.fill: parent; z: 1
            visible: appMenu.shown || (home.restoringMenuFocus && appMenu.visible)
            acceptedButtons: Qt.AllButtons
            onClicked: if (appMenu.shown) home.closeMenu(true)
            onWheel: wheel.accepted = true
        }
    }

    Item {
        id: shelfBackground
        parent: homeScene; z: -2; anchors.fill: parent
        opacity: arrival.wallpaperLight * saver.wallInk
    }
    Loader {
        id: folderGlass
        anchors.fill: parent; visible: false
        active: home.apps.some(function (app) { return !!app.folder; })
        sourceComponent: PosterBlur { scene: shelfBackground }
    }
    Backdrop {
        parent: shelfBackground; z: -1
        id: backdrop
        arrivalZoom: arrival.zoom * saver.wallZoom
        settlingArrival: arrival.waiting || arrival.elapsed < 80
        lightAppearance: settingsView.light
        showShelfScrim: !home.carouselFull
        detailShade: home.filmDetailOpacity
        artSize: home.art4k ? Qt.size(3840, 2160) : Qt.size(1920, 1080)
        gridFrost: home.gridFrost
        gridShade: home.gridShade
        frostLevel: settings.open ? 1 : 0
        onShown: { home.shownScene = scene; shelfFaces.display(scene, front); home.scheduleCarousel(); }
        onTurningChanged: if (!turning && home.carouselFull && !home.filmDetails && pagerIdle.running) pagerIdle.arm()
        onBridgeFinished: {
            var app = home.apps[home.shelfApp];
            if (app && app.id === provider && home.page === 1 && home.selected === home.shelfApp &&
                    !home.grid && !home.editing && home.style === 'carousel') {
                home.page = 0;
                home.render(false, {direction: -1, automatic: true, landing: true});
            }
        }
        Behavior on frostLevel { NumberAnimation { duration: 400 } }
    }

    Item {
        id: homeLayer
        parent: homeScene
        anchors.fill: parent
        transform: Translate { y: home.height * (arrival.drawerOffset + saver.drawerOffset) }
        opacity: arrival.drawerLight * saver.drawerInk

        // ---- Clock + avatar pill ----
        Item {
            id: statusReveal; parent: menuScene; anchors.fill: parent; z: 1
            opacity: appMotion.statusInk * saver.statusInk
            visible: arrival.focusReady && opacity > 0
        }
        Item {
            id: status
            parent: statusReveal
            z: 1 // Above the entire moving shelf and drawer, including during the pill's exit.
            x: 1920 - 50 - width
            y: 50
            property real mediaReveal: home.mediaActive ? 1 : 0
            Behavior on mediaReveal { NumberAnimation { duration: 240; easing.type: Easing.InOutCubic } }
            property real quietReveal: home.prefs.doNotDisturb ? 1 : 0
            Behavior on quietReveal { NumberAnimation { duration:195; easing.type:Easing.OutCubic } }
            // The passive status indicators occupy 60-point slots on the 1080p Home layout.
            readonly property real indicatorSlot: 60
            width: Math.ceil(statusRow.implicitWidth) + 26
            height: 60
            transformOrigin: Item.Right
            property real modeScale: 1
            scale: modeScale * appMotion.statusScale * saver.statusScale
            opacity: 1
            visible: opacity > 0
            state: !arrival.focusReady ? "awaitingArrival" :
                   home.statusShown && !home.noticeOwnsSlot ? "" : "concealed"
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
                    NumberAnimation { property: "opacity"; duration: 240; easing.type: Easing.Bezier; easing.bezierCurve: [0.20,0.13,0.11,1,1,1] }
                }
            ]
            StatusGlass {
                anchors.fill: parent
                scene: status.visible && statusReveal.visible ? shelfBackground : null
                sampleScale: status.scale
                origin: Qt.point(status.x + status.width * (1 - sampleScale),
                                 status.y + status.height * (1 - sampleScale) / 2)
            }
            MouseArea { anchors.fill: parent; onClicked: home.toggleControlCenter() }
            Row {
                id: statusRow
                x: parent.width - width - 6
                height: parent.height
                spacing: 10
                Item {
                    width: clock.implicitWidth + status.indicatorSlot * (status.mediaReveal + status.quietReveal)
                    height: parent.height
                    UiText {
                        id: clock
                        anchors.verticalCenter: parent.verticalCenter
                        font.weight: Font.DemiBold; font.pixelSize: 26
                        color: Qt.rgba(1, 1, 1, 0.60)
                        function update() {
                            var now = new Date();
                            text = home.formatClock(now);
                            home.clockTime = now.getTime();
                        }
                        Component.onCompleted: update()
                        Timer { interval: 15000; repeat: true; running: true; onTriggered: clock.update() }
                    }
                    PlaybackGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        x: clock.width + 21
                        width: 27; height: 27
                        opacity: status.mediaReveal
                        visible: opacity > 0
                        scale: 0.78 + 0.22 * opacity
                        playing: !!home.media.playing && home.statusShown && !home.away
                    }
                    SymbolIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        x: clock.width + 22 + status.indicatorSlot * status.mediaReveal
                        width: 25; height: 25
                        opacity:status.quietReveal; visible:opacity>0; scale:.8+.2*opacity
                        profile:"status"; glyph:'moon-fill'
                    }
                }
                Rectangle {
                    id: passiveAvatar
                    width: 48; height: 48; radius: 24
                    anchors.verticalCenter: parent.verticalCenter
                    antialiasing: true
                    opacity: controlCenter.item && controlCenter.item.usesStatusAvatar ? 0 : 1
                    gradient: Gradient { GradientStop { position: 0; color: '#8e8e93' } GradientStop { position: 1; color: '#48484a' } }
                    Image {
                        id: avatarImage
                        anchors.fill: parent
                        source: home.initial ? '' : '../../assets/ui/profile-avatar.png'
                        sourceSize: Qt.size(96, 96)
                        visible: false
                    }
                    ShaderEffect {
                        anchors.fill: parent
                        visible: !home.initial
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
                    UiText {
                        anchors.centerIn: parent
                        visible: !!home.initial
                        text: home.initial
                        color: 'white'
                        font.weight: Font.DemiBold; font.pixelSize: 20
                    }
                }
            }
        }

        // Keep at most the Dock's first recommendations and the selected grid app decoded.
        Image {
            id: rewindPicture
            visible: false; asynchronous: true; sourceSize: backdrop.artSize; fillMode: Image.PreserveAspectCrop
            source: {
                var items = home.itemsOf(home.shelfApp);
                return home.mode === 'home' && home.style === 'carousel' && items.length > 2 &&
                       home.page === items.length - 1 ? items[1].backdrop : '';
            }
        }
        Repeater {
            id: firstPictures
            model: home.cols + 1
            Image {
                readonly property int appIndex: index < home.cols ? index : home.shelfApp >= home.cols ? home.shelfApp : -1
                visible: false; asynchronous: true; cache: true
                fillMode: Image.PreserveAspectCrop; sourceSize: backdrop.artSize
                source: appIndex >= 0 ? home.firstPicture(appIndex) : ''
                onStatusChanged: {
                    if (status === Image.Ready) home.showReadyPicture(appIndex);
                    else if (status === Image.Error && home.tmdbStyle(appIndex) === 'row')
                        home.shelfImageFailed(home.itemsOf(appIndex)[0], source);
                }
            }
        }
        // At most three cards fit across the screen. The first uses the backdrop's existing texture.
        Repeater {
            id: wallPictures
            model: 2 * (home.cols + 1)
            Image {
                readonly property int groupIndex: Math.floor(index / 2)
                readonly property int appIndex: groupIndex < home.cols ? groupIndex : home.shelfApp >= home.cols ? home.shelfApp : -1
                readonly property var recommendation: home.tmdbStyle(appIndex) === 'row' ?
                    home.itemsOf(appIndex)[1 + index % 2] : null
                source: recommendation && recommendation.card || ''
                onStatusChanged: if (status === Image.Error) home.shelfImageFailed(recommendation, source)
                sourceSize: Qt.size(1280, 720); fillMode: Image.PreserveAspectCrop
                visible: false; asynchronous: true
            }
        }
        // The shelf app's TMDB logos, fetched ahead (TitleMark's decode width and fill mode: the image cache keys on both): each
        // show's title is ready when the carousel flips to it, instead of its name showing until the logo downloads.
        Repeater {
            model: home.tmdbStyle(home.shelfApp) === 'carousel' ? home.itemsOf(home.shelfApp).map(function (it) { return it.logo || ''; }) : []
            Image { visible: false; asynchronous: true; source: modelData; sourceSize.width: 700; fillMode: Image.PreserveAspectFit }
        }
        // The carousel's previous and next backdrops, decoded ahead (as SceneLayer decodes them), so a flip starts its
        // dissolve at once.
        Repeater {
            model: {
                var items = home.styleOf(home.shelfApp) === 'carousel' ? home.itemsOf(home.shelfApp) : [], n = items.length;
                return n > 1 ? [items[(home.page + 1) % n].backdrop, items[(home.page + n - 1) % n].backdrop] : [];
            }
            Image { visible: false; asynchronous: true; source: modelData; sourceSize: backdrop.artSize; fillMode: Image.PreserveAspectCrop }
        }
        Column {
            id: shelfHint
            z: 0.5
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property bool full: home.prefs.shelfHint === 'full'
            y: home.barY - (full ? 69 : 41)
            spacing: 5
            readonly property bool carouselVisible: !!home.shownScene && home.shownScene.style === 'carousel' &&
                !!home.shownScene.item && (home.mode === 'home' || home.editing)
            readonly property bool settled: home.gridProgress === 0 && ((!home.returningToDock && home.shelfDirection !== 0) ||
                (home.apps[home.selected] && home.shownScene && home.apps[home.selected].id === home.shownScene.appId))
            readonly property bool on: carouselVisible && (home.editing || settled) && !settings.open && !folderGrid.blocking && !confirmDialog.blocking
            opacity: hintFade.progress * saver.wallInk
            visible: opacity > 0
            TimedBlend { id: hintFade; active: shelfHint.on; inMs: 480; outMs: home.grid ? 145 : 480 }
            ShelfHintArrow {
                anchors.horizontalCenter: parent.horizontalCenter
                background: backdrop
                screenX: shelfHint.x + x
                screenY: shelfHint.y + y
            }
            UiText {
                visible: shelfHint.full
                text: Ui.text('Swipe up for full screen')
                font.pixelSize: 22; font.weight: Font.DemiBold
                color: Qt.rgba(1, 1, 1, 0.72)
            }
        }

        Item {
            id: shelfFaces
            parent: shelfBackground; anchors.fill: parent
            scale: arrival.zoom * saver.wallZoom
            property int current: -1
            function display(scene, layer) {
                var old = current >= 0 ? faces.itemAt(current) : null;
                // Browsing within a wall keeps its card delegates, scroll and keyboard focus.
                if (old && old.scene && (old.scene.key === scene.key || (scene.style === 'row' &&
                    old.scene.style === 'row' && old.scene.appId === scene.appId))) {
                    old.scene = scene;
                    old.pictureLayer = layer;
                    return;
                }
                if (old) old.active = false;
                current = current === 0 ? 1 : 0;
                var next = faces.itemAt(current);
                if (next) next.enter(scene, layer);
            }
            Repeater {
                id: faces; model: 2
                ShelfFace {
                    hiddenPoster: appMotion.hiddenTile
                    landingInk: appMotion.landingInk
                    parent: backdrop.wallDissolve && pictureLayer ? pictureLayer : shelfFaces
                    groupWithPicture: backdrop.wallDissolve
                    immediateAppearance: backdrop.settlingArrival
                    homeView: home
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
            width: home.width; height: 770
            enabled: (home.mode === 'home' || (home.mode === 'shelf' && home.style === 'row')) &&
                !home.menuApp && !home.restoringMenuFocus && !home.settingsOpenNow() && !home.editing && !home.visualEdit
            hoverEnabled: home.pointerEnabled
            property point last: Qt.point(-1, -1)
            onEntered: last = Qt.point(mouseX, mouseY)
            onExited: last = Qt.point(-1, -1)
            onPositionChanged: {
                var moved = last.x >= 0 && (mouse.x !== last.x || mouse.y !== last.y);
                last = Qt.point(mouse.x, mouse.y);
                if (moved && home.interactiveShelf === 'row') selectCard(mouse.x, mouse.y);
            }
            function selectCard(x, y) {
                var index = shelfFaces.cardAt(shelfPointer, x, y);
                if (index < 0) return false;
                if (home.mode !== 'shelf' || index !== home.card) {
                    home.card = index; home.setMode('shelf'); home.render();
                }
                return true;
            }
            onClicked: {
                if (home.interactiveShelf === 'carousel') home.enterShelf();
                else if (home.interactiveShelf === 'row' && selectCard(mouse.x, mouse.y)) home.press();
            }
        }

        MouseArea {
            anchors.fill: parent
            visible: home.carouselFull
            hoverEnabled: home.pointerEnabled
            onPositionChanged: if (home.pointerEnabled) pagerIdle.arm()
            onClicked: { if (!home.filmDetails) home.press(); else pagerIdle.arm(); }
        }

        Repeater {
            model: 2
            FilmPage {
                pictureLayer: backdrop.layerAt(index)
                homeView: home
            }
        }
        FilmPager {
            onScreen: home.carouselFull && (home.filmDetails || pagerIdle.running)
            count: home.carouselFull ? home.itemsOf(home.shelfApp).length : 0
            background: backdrop
            onNavigate: home.shelfKey(step < 0 ? Qt.Key_Left : Qt.Key_Right, false)
        }

        // ---- Dock glass (moves with the Dock row) ----
        Shadow {
            x: dockGlass.x - blur
            y: dockGlass.y - blur + dy
            shapeW: dockGlass.width; shapeH: dockGlass.height
            radius: dockGlass.radius; rightRadius: dockGlass.rightRadius
            blur: 44; dy: 4; strength: 0.035
        }
        Glass {
            id: dockGlass
            sampleScale: 1 / (arrival.zoom * saver.wallZoom)
            screenX: (x - home.width/2) * sampleScale + home.width/2
            screenY: (y + home.height * (arrival.drawerOffset + saver.drawerOffset) - home.height/2) * sampleScale + home.height/2
            property Item firstTile
            property Item lastTile
            function syncEnds() {
                firstTile = tileRepeater.itemAt(0);
                lastTile = tileRepeater.itemAt(home.cols - 1);
            }
            readonly property real leftLift: firstTile ? firstTile.scaleLight : 0
            readonly property real rightLift: lastTile ? lastTile.scaleLight : 0
            x: home.barX - 11 * leftLift
            y: home.barY + home.dockShift
            width: home.width - x - (home.barX - 11 * rightLift)
            height: 230
            lightA: backdrop.back.brightness; sharpA: backdrop.back.sharp; frostA: backdrop.back.frost
            lightB: backdrop.front.brightness; sharpB: backdrop.front.sharp; frostB: backdrop.front.frost
            shiftA: backdrop.back.pictureShift; shiftB: backdrop.front.pictureShift
            pageDirection: backdrop.pageDirection; pageEdge: backdrop.pageEdge
            fade: backdrop.mix
            radius: 71 - 9 * leftLift
            rightRadius: 71 - 9 * rightLift
            // Sample the same frost as the backdrop throughout drawer travel.
            frosted: Math.max(backdrop.frostLevel, home.gridFrost)
        }

        // ---- App icons: the Dock row and the grid below it ----
        Rectangle {
            anchors.fill: parent; z: 1
            color: "black"; opacity: appMenu.shown && !folderGrid.blocking ? 0.30 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        ListModel { id: appModel }
        Connections {
            target: appModel
            onRowsMoved: Qt.callLater(dockGlass.syncEnds)
        }
        Repeater {
            id: tileRepeater
            model: appModel
            onCountChanged: Qt.callLater(dockGlass.syncEnds)
            delegate: Tile {
                id: tileItem
                transitionOpacity: appMotion.hiddenTile === tileItem ? appMotion.landingInk : 1
                readonly property int r: Math.floor(index / home.cols)
                app: (home.rev, home.appById[aid] || ({}))
                visible: !app.gap
                departing: !!home.fadingRemovals[aid] || !!(home.pendingMove && !home.pendingMove.source && home.pendingMove.id === aid)
                enabled: !departing
                appearOnInsert: !!(home.arrivingMove && !home.arrivingMove.target && home.arrivingMove.id === aid)
                folderContent: folderComponent
                property real layoutColumn: index % home.cols
                property real layoutRow: r
                Behavior on layoutColumn { enabled: home.editing || layoutSettle.running; ReorderAnimation {} }
                Behavior on layoutRow { enabled: home.editing || layoutSettle.running; ReorderAnimation {} }
                readonly property real dockY: home.dockTop + home.dockShift
                readonly property real gridY: home.gridTop + home.gridShift
                x: home.marginX + layoutColumn * (home.tileW + home.gap)
                y: layoutRow < 1 ? dockY + (gridY - dockY) * layoutRow : gridY + (layoutRow - 1) * home.rowPitch
                inGrid: r > 0
                focused: index === home.focusIndex
                editing: home.editing
                suppressLabel: home.restoringMenuFocus
                readonly property bool ownsMenu: focused && !!home.menuApp && home.menuApp.id === app.id
                menuSelected: ownsMenu && appMenu.shown
                holding: focused && !folderGrid.blocking && (home.pressTarget === 'held' || (ownsMenu && !appMenu.shown) || (pointer.pressed && !home.menuApp && !home.editing && !home.visualEdit))
                pressed: focused && home.pressTarget === 'tile'
                MouseArea {
                    anchors.fill: parent
                    id: pointer
                    pressAndHoldInterval: home.longPressMs
                    hoverEnabled: home.pointerEnabled
                    onPressed: { backSaverDelay.stop(); saver.activity(); home.selectStarted = Date.now(); }
                    onReleased: dragHold.stop()
                    onCanceled: dragHold.stop()
                    onPressAndHold: {
                        if (home.editing || home.visualEdit || home.settingsOpenNow() || home.menuApp || home.restoringMenuFocus) return;
                        home.focusTile(index);
                        home.openAppMenu();
                        if (home.menuApp) dragHold.arm(home.menuApp.id);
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
                        home.touchEditTimer();
                        home.pointerLive = true;
                        if (!home.editing && !home.menuApp && !home.restoringMenuFocus && Date.now() > home.pointerLockUntil && !home.settingsOpenNow()) home.focusTile(index);
                    }
                    onClicked: {
                        if (home.settingsOpenNow() || home.menuApp || home.restoringMenuFocus) return;
                        home.touchEditTimer();
                        if (home.editing) { home.placeEditApp(index); return; }
                        if (home.visualEdit) { home.chooseEditApp(index); return; }
                        home.focusTile(index);
                        home.press();
                    }
                }
            }
        }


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
            home.touchEditTimer();
            if (Date.now() - at < 280 || !wheel.angleDelta.y || home.editing || home.restoringMenuFocus) return;
            at = Date.now();
            var down = wheel.angleDelta.y < 0;
            if (settings.open) { home.settingsKey(down ? Qt.Key_Down : Qt.Key_Up, false); return; }
            if (home.visualEdit) { home.move(0, down ? 1 : -1); return; }
            if (home.mode === 'shelf') { if (down) home.shelfKey(Qt.Key_Down, false); return; }
            home.gridKey(down ? Qt.Key_Down : Qt.Key_Up);
        }
    }

    // ---- App menu (hold OK on an app) ----
    Component {
        id: folderComponent
        FolderGrid {
            overlay: folderLayer
            hiddenTile: appMotion.hiddenTile
            landingInk: appMotion.landingInk
            thumbnailBackdrop: folderGlass.item ? folderGlass.item.texture : null
            backdropSize: Qt.size(shelfBackground.width, shelfBackground.height)
            homeTile: parent ? parent.hostTile : null
            homeLight: homeTile ? homeTile.focusLight : 0
            reflowing: layoutSettle.running
            fadingRemovals: home.fadingRemovals
            leavingId: home.pendingMove && home.pendingMove.source === folderId ? home.pendingMove.id : ''
            arrivingId: home.arrivingMove && home.arrivingMove.target === folderId ? home.arrivingMove.id : ''
            folder: homeTile ? homeTile.app : null
            backgroundItem: homeScene
            onLaunchMember: home.launch(member)
            onRenameRequested: home.renameFolder(folder)
            menuMember: shown && appMenu.shown && home.menuApp ? home.menuApp.id : ''
            inputBlocked: !!home.menuApp || home.restoringMenuFocus || confirmDialog.active || nameDialog.visible
            suspendFocus: home.restoringMenuFocus || confirmDialog.active || nameDialog.visible
            holding: home.pressTarget === 'held'
            holdInterval: home.longPressMs
            onMenuRequested: { home.openAppMenu(); if (home.menuApp) dragHold.arm(home.menuApp.id); }
            onPointerHeld: home.selectStarted = Date.now()
            onPointerReleased: dragHold.stop()
            onReorderRequested: home.reorderFolderMember(folderId, memberId, targetId)
            onBlockingChanged: if (!blocking) home.pointerLockUntil = Date.now() + 240
            onShownChanged: if (!shown && home.menuApp && !home.menuApp.folder) home.closeMenu()
        }
    }

    AppMenu {
        id: appMenu
        onRevealChanged: home.openFolderForRenameWhenReady()
        primary: true
        parent: menuScene; z: 2
        inactive: folderMenu.shown
        sceneSource: launcherScene
        onVisibleChanged: if (!visible) {
            if (home.restoringMenuFocus) menuFocusDelay.restart();
            confirmDialog.present(true);
        }
        onHovered: index = row
        onActivated: { folderMenu.shown = false; index = row; home.menuActivate(); }
    }

    AppMenu {
        id: folderMenu
        parent: underlying; z: 1
        sceneSource: menuScene
        onHovered: index = row
        onActivated: { index = row; home.menuActivate(); }
    }

    // ---- Settings ----
    SettingsPages {
        id: settingsPages
        dialog: confirmDialog
        host: home
        view: settingsView
        refreshTask: iconRefresh
        clockDisplay: clock
        hint: shelfHint
    }
    SettingsView {
        id: settingsView
        parent: underlying; z: appMotion.localCard || !settings.open && recentTasks.visible ? -1 : 2
        appearance: home.prefs.appearance || 'Automatic'
        daylight: home.daylight
        opened: settings.open || recentTasks.showingSettings
        chooserShift: aerialChooser.travel
        chooserObscure: aerialChooser.departure
        suspendFocus: confirmDialog.active || controlCenter.opened || aerialChooser.blocking
        reveal: appMotion.localCard || recentTasks.showingSettings ? 1 : settingsFade.progress
        pointerEnabled: home.pointerEnabled
        onTransitioningChanged: home.showSaverDisabledNotice()
        onDeferredKeyReady: if (settings.open && !confirmDialog.active && !nameDialog.visible)
                                home.settingsKey(key, home.isBack(key))
        onHovered: if (settings.open) { var level = settings.stack[settings.stack.length - 1]; level.index = row; settingsView.selectRow(row); }
        onClicked: if (settings.open) { hovered(row); home.settingsKey(Qt.Key_Return, false); }
        TimedBlend { id: settingsFade; active: settings.open; inMs: 250; outMs: 300 }
    }

    Loader {
        id: legalLoader
        parent: underlying
        anchors.fill: parent
        z: 2.5
        active: false
        visible: active
        sourceComponent: LegalReader {
            scene: settingsView
            light: settingsView.light
            onFinished: legalLoader.active = false
        }
    }

    ConfirmDialog {
        id: confirmDialog
        parent: underlying
        z: 3
        lightAppearance: settingsView.light
        onActiveChanged: if (!active && !notices.length && !settings.open) {
            home.restoringMenuFocus = true;
            menuFocusDelay.restart();
        }
        sceneSource: aerialChooser.opened ? aerialChooser : settings.open ? settingsView : menuScene
        anchors.fill: parent
    }

    RenameDialog {
        id: nameDialog
        parent: underlying; z: 4
        lightAppearance: settings.open && settingsView.light
        anchors.fill: parent
        backKeys: home.backKeys
        backgroundItem: settings.open ? settingsView : folderGrid.blocking ? folderLayer : homeScene
        onClosed: home.forceActiveFocus()
    }

    ControlCenterHost {
        id: controlCenter
        localSurface: home
        externalWindow: home.shellWindow
        onOpenedChanged: {
            if (opened && home.pinReturnOrigin.width > 0) Qt.callLater(home.finishPinReturn);
            else if (opened) home.companionCameraId="";
            else if (home.cameraPinned) home.companionCameraId=home.pinnedId;
        }
        onStandbySelected: home.requestStandby()
        onDestinationSelected: home.openCenterDestination(destination, fromExternal)
        sourceComponent: ControlCenter {
            id: centerView
            device: home.deviceStatus
            media: home.media
            avatarOrigin: home.away ? Qt.rect(0,0,0,0) : home.centerAvatarOrigin
            cameraImage:home.cameraImage; cameraFeed:cameraFeedLoader; cameraName:home.cameraName
            snapshotTime: Number(home.cameraSnapshot.timestamp || 0)
            onCameraInUseChanged: if (cameraInUse) {
                home.refreshCameraSnapshot();
                home.companionCameras.forEach(function(camera) {
                    if (camera.id !== home.cameraSnapshotId) home.fetchCameraSnapshot(camera.id, false);
                });
            }
            Timer {
                interval: 30000; repeat: true
                running: centerView.opened && centerView.page === "home" && centerView.hasHomeCamera &&
                         !(home.cameraFeedLoader && home.cameraFeedLoader.item && home.cameraFeedLoader.item.hasFrame)
                onTriggered: home.fetchCameraSnapshot(home.cameraSnapshotId, true)
            }
            hasHomeCamera: home.hasHomeCamera
            cameraChoices: home.viewerCameras.length
            cameraHost: home
            cameraBackground: home.externalCenter ? null : underlying
            cameraIndex: Math.max(0, home.viewerCameras.indexOf(home.companionCamera))
            companionScenes: home.companionScenes
            showHomeTab: home.companionHomeAvailable
            cameraSymbol: home.companionCamera ? home.companionCamera.symbol : ""
            canPinCamera: home.cameraPiPEnabled
            pinCorner: home.pinCorner
            cameraAccessories: home.companionCamera ? home.companionCamera.accessories : []
            onAccessoryRequested: function(accessoryId) {
                home.toggleCameraAccessory(home.companionCamera, accessoryId);
            }
            onCameraStep: home.cycleCompanionCamera(direction)
            runScene: function(id, done) { companion.runScene(id, done); }
            onCameraOpened:home.cameraPinned=false
            onPinRequested: {
                if (home.cameraPiPEnabled) { home.pinnedStill=still; home.cameraPinned=true; }
                controlCenter.dismiss();
            }
            onMediaToggleRequested: home.toggleMediaPlayback()
            onMediaAppRequested: {
                controlCenter.dismiss();
                home.launch(home.appById[id] || { id:id, name:home.media.name || id });
            }
            endTimeText: device.deadline ? home.formatClock(new Date(device.deadline)) : ''
            onPowerRequested: {
                controlCenter.powerPending = true;
                controlCenter.dismiss();
            }
            onDestinationRequested: controlCenter.selectDestination(destination)
            scene: home.externalCenter ? home.shellWindow.liveScene : localOverlay.item
            sampledBackground: true
            doNotDisturb: !!home.prefs.doNotDisturb
            onQuietRequested: home.setPref('doNotDisturb',!home.prefs.doNotDisturb)
            clockText: clock.text; initial: home.initial
            pointerEnabled: home.pointerEnabled
        }
    }

    // Both camera views consume the same decoder, including the handoff to PiP.
    readonly property Item cameraFeedLoader: cameraFeedAt(Math.max(0, viewerCameras.indexOf(companionCamera)))
    function cameraFeedAt(index) {
        return index >= 0 && index < cameraFeeds.count ? cameraFeeds.itemAt(index) : null;
    }
    // Keep the selected decoder alive when its grid tile becomes the full-screen view.
    Item {
        parent: home.cameraPinned || home.externalCenter ? passive.hudSurface : home
        Repeater {
            id: cameraFeeds
            model: Math.max(1, home.viewerCameras.length)
            delegate: CameraStream {
                id: viewedFeed
                readonly property var device: home.viewerCameras[index] || null
                readonly property bool current: device ? !!home.companionCamera && device.id === home.companionCamera.id :
                                                        !home.companionCamera
                readonly property bool focused: current && !!controlCenter.item && controlCenter.item.page==="home" && controlCenter.item.row===0
                width: current && (home.centerCameraExpanded || home.doorbellExpanded || focused) ? 1920 : 568
                height: width*9/16
                readonly property bool reportedOffline: !!device && device.available===false
                readonly property bool offline: reportedOffline || (!!device && !!home.offlineCameras[device.id])
                readonly property bool live: !!item && item.hasFrame && !reportedOffline
                onLiveChanged: if (live && snapshotId) home.setCameraOffline(snapshotId,false)
                onDeviceChanged: if (device && device.available===false) home.setCameraOffline(device.id,true)
                // Allow the local JPEG bridge its full 15 s first-frame wait.
                Timer {
                    interval: 16000
                    running: viewedFeed.requested && !!viewedFeed.snapshotId && !viewedFeed.live && !viewedFeed.offline
                    onTriggered: home.setCameraOffline(viewedFeed.snapshotId,true)
                }
                endpoint: reportedOffline ? "" : device ? device.stream : home.cameraStream
                requested: home.cameraPinned && !!device && device.id===home.pinnedId || !!controlCenter.item && controlCenter.item.cameraInUse &&
                           (current || controlCenter.item.gridActive)
                nativePlayer: home.cameraPlayer
                snapshotId: device && !device.preview ? device.id : ""
                onSnapshotReady: function(cameraId, snapshot) {
                    if (home.offlineCameras[cameraId]) return;
                    companion.cameraSnapshot(cameraId, snapshot, function(result) { home.storeCameraSnapshot(cameraId, result); });
                }
            }
        }
    }
    Rectangle {
        parent: passive.hudSurface
        anchors.fill: parent; z: 100; color: "#50000000"
        opacity: home.pinControlsActive ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration:140 } }
    }
    CameraPictureInPicture {
        id: pinnedCamera
        buttonHint: home.prefs.buttonHint || "LG Magic Remote"
        pinned: home.cameraPinned
        parent: passive.hudSurface
        corner:home.pinCorner; controlsVisible:home.pinControlsActive; pointerEnabled:home.pointerEnabled
        cameraName:home.cameraName; videoFeed:cameraFeedLoader
        cameraSymbol: home.companionCamera ? home.companionCamera.symbol : ""
        visible: home.cameraPinned && (!controlCenter.opened || home.pinReturnOrigin.width > 0); z: 101
        imageSource: visible ? (home.pinnedStill ? home.pinnedStill.url : home.cameraImage) : ""
        onControlsRequested: home.activatePinControls()
        onDismissControlsRequested: home.dismissPinControls()
        onCloseRequested: home.closeCameraPin()
        onClosed: home.cameraPinned=false
        onExpandRequested: home.openPinnedCamera()
        onCornerRequested: home.pinCorner=nextCorner
    }
    function activatePinControls() {
        if (!cameraPinned || pinnedCamera.closing || !cameraPiPEnabled || controlCenter.opened) return false;
        if (pinControlsActive) return true;
        pinControlsActive=true;
        if (away && nativeCameraControls) shellWindow.mountPinControls();
        else forceActiveFocus();
        return true;
    }
    function dismissPinControls() {
        pinControlsActive=false;
        if (nativeCameraControls) shellWindow.unmountPinControls();
    }
    function closeCameraPin() {
        if (pinnedCamera.closing) return;
        pinReturnOrigin=Qt.rect(0,0,0,0);
        if (pinnedCamera.visible) pinnedCamera.close();
        else cameraPinned=false;
        dismissPinControls();
    }
    function openPinnedCamera() {
        if (!cameraPinned || !cameraPiPEnabled || pinReturnOrigin.width>0) return;
        pinReturnOrigin=pinnedCamera.currentRect;
        pinControlsActive=false;
        if (away && nativeCameraControls) shellWindow.present();
        else toggleControlCenter();
        if (controlCenter.opened) Qt.callLater(finishPinReturn);
    }
    function finishPinReturn() {
        if (!controlCenter.opened || !cameraPinned || pinReturnOrigin.width<=0) return;
        var origin=Qt.rect(pinReturnOrigin.x,pinReturnOrigin.y,pinReturnOrigin.width,pinReturnOrigin.height);
        pinReturnOrigin=Qt.rect(0,0,0,0);
        controlCenter.item.openCamera(origin);
    }

    property string volumeRoute: ""
    readonly property bool volumeVisible: passive.volumeVisible
    function displayVolume(value,delta,receiver,muted,pending) { passive.displayVolume(value,delta,receiver,muted,pending); }

    /* Load the optional local profile initial. */
    property string profileDefault: ''
    readonly property string initial: typeof prefs.profileInitial === 'string' ? prefs.profileInitial : profileDefault
    function loadProfile() {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            var p;
            try { p = JSON.parse(xhr.responseText); } catch (e) { return; }
            profileDefault = p && typeof p.initial === 'string' ? p.initial.trim().slice(0, 1).toUpperCase() : '';
        };
        xhr.open('GET', onTv ? 'file://' + Cat.DATA_DIR + '/profile.json' : Qt.resolvedUrl('../../.preview/profile.json'));
        try { xhr.send(); } catch (e) {}
    }

    // Start-up.
    Component.onCompleted: {
        if (nativeCameraControls) Store.set("cameraRemoteMode",cameraRemoteMode);
        var launchKind = (launchParams || {}).activateType;
        var backgroundStart = launchKind === 'shellWarm' || launchKind === 'shellCenter' || launchKind === 'shellSaver';
        if (backgroundStart) arrival.settle();
        else handoff.lastReturnVisit = handoff.frameRecord('foreground').visit || 0;
        readIconPack();
        loadProfile();
        loadTmdbKey();
        var storedPrefs = Store.get('prefs', {}) || {};
        if (storedPrefs.saverSelection === 'Disabled') {
            storedPrefs.saverSelection = 'Aerials';
            storedPrefs.saverMinutes = 0;
            Store.set('prefs', storedPrefs);
        }
        prefs = storedPrefs;
        tmdbContext = Locale.context(localeOptions());
        cacheFresh = loadCache();
        readTvLocale();
        sources = Store.get('inputInventory', []) || [];
        readSources();
        updateApps();
        readApps();
        var p = launchParams || {};
        if (launchFocus(p) >= 0) openAt(launchFocus(p)); else openAt(0);
        if (p.activateType === 'recents') Qt.callLater(function(){openRecentTasks(p.origin || '');});
        else if (p.activateType === 'settings') openSettings();
        else if (p.activateType === 'controlCenter') toggleControlCenter();
        else if (p.activateType === 'network') openNetworkSettings(true);
    }
}
