import QtQuick 2.9
import "../../app/shell"
import "../../app/data"
import "../../app/ui"
import QtQuick.Window 2.3
import "../../app/data/Catalog.js" as Cat
import "../../app/data/Store.js" as Store
import "../../app/data/HomeAppearance.js" as HomeAppearance

// Home and setup share the desktop service stubs and scripted input.
FocusScope {
    id: win
    CustomIcons { id: previewIcons; folder: String(Ui.customFolder) + "apps/" }
    readonly property var setup: setupLoader.item
    readonly property bool setupPreview: Qt.application.arguments.indexOf("--oobe") >= 0
    property bool settingUp: setupPreview
    readonly property string setupStep: setupLoader.item ? setupLoader.item.currentStep : ""
    property var setupChoices: snapshot && snapshot.setupChoices || null
    // Hand off the same asynchronous listener used by setup. Home can start
    // even if the companion is still publishing its address or unavailable.
    property string setupReceiver
    readonly property string receiver: setupPreview ? setupReceiver
        : typeof previewCompanionAddress === "undefined" ? "" : previewCompanionAddress
    Connections {
        target: win.setupPreview ? setupService : null
        function onListening(address, host) { win.setupReceiver=address; }
    }
    function prepareHome(choices) {
        setupChoices=choices;
        if (!setupService.finish(choices)) { setup.finishFailed(); return; }
        Store.reloadSetup();
        player.active=true;
    }
    // Warm up the first scene behind Welcome. Release the arrival clock only
    // after a prepared frame has swapped and the welcome mark has faded.
    readonly property bool preparedHome:settingUp && player.status===Loader.Ready &&
                                        !!home && home.arrivalReady
    Connections {
        target:win.Window.window
        enabled:win.preparedHome && !setupLoader.revealing
        function onFrameSwapped() {
            if (!win.preparedHome || !win.setup || setupLoader.revealing) return;
            setupLoader.revealing=true;
            win.setup.revealHome();
        }
    }
    function enterHome() {
        settingUp=false;
        home.forceActiveFocus();
    }
    Loader {
        id:setupLoader
        property bool revealing:false
        anchors.fill:parent; z:500
        active:win.setupPreview
        source:active ? "PreviewSetup.qml" : ""
        focus:win.settingUp
        opacity:win.settingUp ? 1 : 0
        Behavior on opacity { NumberAnimation { duration:380; easing.type:Easing.InOutSine } }
        onOpacityChanged:if (!opacity && !win.settingUp) active=false
        onLoaded: {
            item.prepareHome.connect(win.prepareHome);
            item.finished.connect(win.enterHome);
            item.forceActiveFocus();
        }
    }
    readonly property string title: settingUp ? "tvOS Suite · Setup" : 'tvos-suite - Local Preview (' + captureWidth + '×' + captureWidth*45/28 + ', ' + captureHz + ' Hz)'
    readonly property var snapshot: typeof tvSnapshot === 'undefined' ? null : tvSnapshot
    readonly property var home: player.item
    // F4 compares the current Home artwork as if it belonged to an external application.
    property bool compareOverlay: Qt.application.arguments.indexOf('--sampled-overlay') >= 0
    property int captureHz: Qt.application.arguments.indexOf('--sample-hz=20') >= 0 ? 20 : Qt.application.arguments.indexOf('--sample-hz=24') >= 0 ? 24 : Qt.application.arguments.indexOf('--sample-hz=30') >= 0 ? 30 : 36
    property int captureWidth: Qt.application.arguments.indexOf('--sample-width=56') >= 0 ? 56 : Qt.application.arguments.indexOf('--sample-width=112') >= 0 ? 112 : 168
    property bool mockWifi: false
    Shortcut {
        sequence: "Shift+F2"
        autoRepeat: false
        onActivated: {
            win.mockWifi = !win.mockWifi;
            if (home) home.deviceStatus.refreshNetwork();
        }
    }
    Shortcut { sequence: "F12"; onActivated: win.captureWidth = win.captureWidth === 168 ? 112 : win.captureWidth === 112 ? 56 : 168 }
    Shortcut { sequence: "F3"; onActivated: win.captureHz = 20 }
    Shortcut { sequence: "Shift+F3"; onActivated: win.captureHz = 24 }
    Shortcut { sequence: "Ctrl+F3"; onActivated: win.captureHz = win.captureHz === 30 ? 36 : 30 }
    Shortcut { sequence: "F4"; onActivated: {
        if (!home || !home.shellWindow) return;
        if (home.externalCenter || home.centerShade>0) home.toggleControlCenter();
        else home.shellWindow.present();
    } }
    Shortcut { sequence: "F5"; enabled: !!win.snapshot && !win.settingUp; onActivated: previewHost.reload(home && home.apps[home.selected] ? home.apps[home.selected].id : '') }
    Shortcut { sequence: "F6"; onActivated: if (home && home.away) win.returnFromDemo(); else win.previewLaunch() }
    Shortcut {
        sequence: "Shift+F12"
        onActivated: if (home && !home.wakeScreenSaver()) home.tryScreenSaver("")
    }
    Shortcut { sequence: "F10"; onActivated: if (home) home.replayArrival() }
    function previewLaunch() {
        if (!home || home.settingsOpenNow()) return;
        var app = home.folderGrid.shown ? home.folderGrid.members[home.folderGrid.selected] : home.apps[home.selected];
        if (!app || app.folder) return;
        if (app.id === Cat.SETTINGS_ID) home.openSettings();
        else home.launch(app);
    }
    function returnFromDemo() {
        if (!home || !home.away) return;
        home.relaunch({t: Date.now()});
        home.forceActiveFocus();
    }
    Shortcut { sequence:"F9"; onActivated:win.toggleMediaDemo() }
    Shortcut { sequence:"Shift+F9"; onActivated:win.toggleMediaDemo(true) }
    function toggleMediaDemo(sparse) {
        if (!home) return;
        home.previewMedia=!home.previewMedia || (!!sparse !== !!home.media.sparse);
        if (home.previewMedia && sparse) {
            var app=home.appById['spotify-beehive'] || {};
            home.media={active:true, sparse:true, audioOnly:true, playing:true, app:'spotify-beehive',
                        appIcon:app.tile || app.icon || '', name:'Spotify', canToggle:false};
            return;
        }
        home.media=home.previewMedia ? {active:true,audioOnly:true,playing:true,canToggle:true,id:'preview',app:'spotify-beehive',sampledAt:Date.now(),duration:214000,position:107000,name:'tvos-suite',title:'Playback Study',artist:'tvos-suite'} : {};
    }
    readonly property string volumeDevice: !home ? "" : home.deviceStatus.localEnabled
        ? home.deviceStatus.activeOutput || "tv_speaker" : home.deviceStatus.remoteOutputs[0] || ""
    property bool previewMuted: false
    onVolumeDeviceChanged: {
        previewMuted=false;
        volumeReply.stop();
        if (home) {
            home.volumeRoute=volumeDevice;
            confirmedLevel=home.deviceStatus.volumeOf(volumeDevice);
        }
    }
    Timer {
        id: volumeReply
        interval: 230
        onTriggered: if (win.home) {
            win.confirmedLevel=win.home.deviceStatus.volumeOf(win.volumeDevice);
            win.home.updateVolume(win.confirmedLevel/100,false);
        }
    }
    function volumeStep(delta) {
        if (!home || !volumeDevice) return;
        if (!home.requireDefaultHome()) return;
        previewMuted=false;
        var outputs=home.deviceStatus, route=volumeDevice;
        var receiver=route==="external_arc" || route==="external_earc";
        var level=outputs.stepPreviewVolume(route,delta*2);
        var wait=receiver && home.volumeVisible;
        if (wait) volumeReply.restart();
        home.volumeRoute=route;
        home.displayVolume((wait ? confirmedLevel : level)/100,delta,receiver,false,receiver);
        if (!wait) confirmedLevel=level;
    }
    property int confirmedLevel: 35
    Shortcut {
        sequence: "Ctrl+M"; autoRepeat: false
        enabled: !!win.home && !!win.volumeDevice && win.home.prefs.replaceVolumeSlider !== false
        onActivated: {
            if (!win.home.requireDefaultHome()) return;
            volumeReply.stop();
            win.previewMuted = !win.previewMuted;
            win.confirmedLevel = win.home.deviceStatus.volumeOf(win.volumeDevice);
            win.home.displayVolume(win.confirmedLevel/100, 0, /^external_e?arc$/.test(win.volumeDevice), win.previewMuted, false);
        }
    }
    Shortcut { sequences: ["]","Ctrl+]"]; onActivated: win.volumeStep(1) }
    Shortcut { sequences: ["[","Ctrl+["]; onActivated: win.volumeStep(-1) }
    Shortcut { sequence: "F7"; onActivated: if (home) home.showNotification('screenshot','','') }
    Shortcut { sequence: "Shift+F7"; onActivated: if (home) home.previewTextNotice(Ui.text("Front Door"), Ui.text("Locked")) }
    function debugDoorbell() {
        if (!home) return;
        var event = previewDoorbell.readEvent();
        if (event) home.ringDoorbell(event);
    }
    Shortcut { sequence: "F8"; onActivated: win.debugDoorbell() }
    // Keep sample cameras out of the paired catalogue and its settings.
    property bool manyCameras: false
    property double sampleTime: Date.now()
    property var sampleLights: ({})
    Shortcut { sequence: "Shift+F8"; onActivated: win.manyCameras = !win.manyCameras }
    function sampleCameras(count) {
        var cameras = [];
        for (var n = 1; n <= count; ++n) {
            var id = 'preview.camera.' + n;
            var camera = HomeAppearance.style({id:id, title:Ui.text('Front Door') + (count > 1 ? ' ' + n : ''),
                stream:'', accessories:[{id:id+'.light',title:Ui.text('Light'),type:'light',on:!!sampleLights[id+'.light']},
                    {id:id+'.switch',title:Ui.text('Switch'),type:'switch',on:!sampleLights[id+'.switch']}]}, {}, true);
            camera.preview = true;
            camera.symbol = 'video.doorbell.fill';
            camera.snapshot = {url: n % 2 && win.snapshot && win.snapshot.doorbellImage ||
                Qt.resolvedUrl('../../assets/ui/screen-saver/aerials.jpg').toString(), timestamp:sampleTime - n*3000};
            camera.toggle = function(key) {
                var next = Object.assign({},win.sampleLights);
                next[key] = !next[key];
                win.sampleLights = next;
            };
            cameras.push(camera);
        }
        return cameras;
    }

    QtObject {
        id: lunaStub
        property int sleepMinutes: 0
        property double sleepUntil: 0
        function readRoutes(done) { done(win.mockWifi ? {} : win.snapshot && win.snapshot.routes || {}); }
        function call(uri, payload, done) {
            if (!done) return;
            if (uri === 'luna://com.webos.service.connectionmanager/getStatus') {
                done(win.mockWifi ? {returnValue:true, wired:{state:"disconnected"},
                     wifi:{state:"connected", ssid:"Aventador", interfaceName:"wlan0",
                           ipAddress:"192.0.2.10", netmask:"255.255.255.0", gateway:"192.0.2.1"}} :
                     win.snapshot && win.snapshot.networkStatus || {returnValue:false});
            } else if (uri === 'luna://com.webos.service.connectionmanager/getinfo') {
                done(win.snapshot && win.snapshot.networkInfo || {returnValue:false});
            } else if (uri === 'luna://com.webos.service.tvReservationAgent/timer/sleep/add') {
                sleepMinutes=Number(payload.sleepTimeMinute); sleepUntil=sleepMinutes ? Date.now()+sleepMinutes*60000 : 0;
                done({returnValue:true});
            } else if (uri === 'luna://com.webos.service.tvReservationAgent/timer/sleep/getRemainTime') {
                var left=Math.max(0,Math.ceil((sleepUntil-Date.now())/1000));
                done({returnValue:true,sleepTimeMinute:Math.floor(left/60),sleepTimeSecond:left%60});
            } else if (payload.category === 'time' && uri.indexOf('com.webos.settingsservice/')>=0) {
                var supported=win.snapshot && win.snapshot.sleepDurations || [120,60,30,15];
                if (uri.endsWith('/getSystemSettingDesc')) {
                    done({returnValue:true,results:[{values:{arrayExt:supported.map(function(m){return {value:String(m)};})}}]});
                } else if (uri.endsWith('/getSystemSettings')) {
                    done({returnValue:true,settings:{sleepTimer:sleepUntil>Date.now() ? String(sleepMinutes) : 'off'}});
                } else if (uri.endsWith('/setSystemSettings')) {
                    var value=payload.settings.sleepTimer, minutes=Number(value);
                    if (value!=='off' && supported.indexOf(minutes)<0) { done({returnValue:false}); return; }
                    sleepMinutes=minutes || 0; sleepUntil=Date.now()+60000*sleepMinutes; done({returnValue:true});
                } else done({returnValue:false});
            } else if (uri === 'luna://com.webos.applicationManager/launch' && home &&
                       payload.id === home.appId && payload.params && ['network','accessibility'].indexOf(payload.params.activateType)>=0) {
                home.away=false;
                home.interruptLaunchCover();
                home.openSettingsSection(false, payload.params.activateType==='network' ? 'network' : 'ax:main');
                done({returnValue:true});
            } else if (uri === 'luna://com.webos.applicationManager/launch' &&
                       (payload.id === 'com.palm.app.settings' || payload.id === Cat.ESCAPE_ID || payload.id === 'com.webos.app.quicksettings')) {
                done({returnValue:false, errorText:'webOS connection unavailable'});
            } else if ((uri === 'luna://com.webos.applicationManager/launch' || uri === 'luna://airplay.service/showAirplayPage') &&
                       home && home.externalCover) {
                var id = payload.id;
                if (id && win.snapshot && !home.installed[id] && !home.previewFrames[id]) {
                    done({returnValue:false, errorText:'app not installed'});
                    return;
                }
                home.away = true;
                done({returnValue:true});
            } else if (win.snapshot && uri === 'luna://com.webos.service.eim/getAllInputStatus') {
                var inventory = win.snapshot.state.inputInventory || [];
                done({returnValue: true, devices: inventory.map(function(d) {
                    return { appId: d.id, label: d.label, id: d.port, connected: d.connected };
                })});
            } else if (win.snapshot && (uri === 'luna://com.webos.appInstallService/remove' ||
                                        uri === 'luna://com.webos.appInstallService/dev/remove')) {
                // Simulate an inventory notification for this preview session only.
                var map = {}, installedApps = win.home.pendingInventory || win.home.installed;
                Object.keys(installedApps).forEach(function (id) { if (id !== payload.id) map[id] = installedApps[id]; });
                done({returnValue: true});
                win.home.receiveInventory(map);
            } else {
                // The preview reads locale and clock from its snapshot; system actions stay local.
                done({returnValue: false});
            }
        }
    }

    Loader {
        id: player
        active: false
        asynchronous:win.settingUp
        onStatusChanged: if (status===Loader.Error && win.settingUp && win.setup) {
            active=false;
            win.setup.finishFailed();
        }
        width: 1920; height: 1080
        readonly property bool widthLimited: win.width * height <= win.height * width
        transformOrigin: Item.TopLeft
        x: widthLimited ? 0 : (win.width - width * scale) / 2
        y: widthLimited ? (win.height - height * scale) / 2 : 0
        clip: true
        scale: widthLimited ? win.width / width : win.height / height
        focus: !win.settingUp
        sourceComponent: Component {
            LauncherSession {
                id: launcher
                property var sharedShelf: typeof previewHost !== "undefined" ? previewHost.currentShelves() :
                                          (win.snapshot && win.snapshot.shelfOverrides || {})
                Connections {
                    target: previewHost
                    onShared: {
                        if (topic === "apps") launcher.sharedShelf = payload;
                        if (topic === "icons") launcher.receiveInventory(payload.installed);
                        launcher.sharedChange(topic);
                    }
                }
                holdArrival:win.settingUp
                shellWindow: previewShell.item
                floatingHudHost: shellWindow && shellWindow.passiveActive ? shellWindow.controls : passiveHud
                floatingHudPending: shellWindow && shellWindow.samplePending
                // The simulated app is in this window until its sampled feed is ready.
                floatingHudScene: shellWindow && shellWindow.liveScene ? shellWindow.liveScene : previewScene
                Item { id: passiveHud; anchors.fill: parent; z:105 }
                Loader {
                    id: previewShell; anchors.fill: parent; z:112
                    active: !!win.snapshot
                    source: active ? "PreviewShell.qml" : ""
                    onLoaded: {
                        item.home = launcher;
                        item.simulateHome = Qt.binding(function(){ return win.compareOverlay; });
                        item.sampleColumns = Qt.binding(function(){ return win.captureWidth; });
                        item.sampleHz = Qt.binding(function(){ return win.captureHz; });
                    }
                }
                luna: lunaStub
                appId: 'io.github.myhades.tvossuite'
                version: win.snapshot ? win.snapshot.version : 'preview'
                previewBuild: win.snapshot ? win.snapshot.build : '—'
                companionAddress: win.receiver
                previewAdapter: PreviewAdapter {
                    // TextInput consumes printable shortcuts before the window sees them.
                    function editorKey(event) {
                        if (event.key === Qt.Key_BracketLeft || event.key === Qt.Key_BracketRight)
                            win.volumeStep(event.key === Qt.Key_BracketLeft ? -1 : 1);
                        else if (event.key === Qt.Key_Backslash)
                            launcher.centerPress(event.key,event.isAutoRepeat);
                        else return false;
                        return true;
                    }
                    host: launcher
                    privacy:!!(win.setupChoices && win.setupChoices.privacy)
                    automatic:!!(win.setupChoices && win.setupChoices.automatic)
                    useHome:(!win.setupChoices || win.setupChoices.useHome !== false) &&
                            Qt.application.arguments.indexOf("--system-home") < 0
                    backups: function() { return previewHost.backups(); }
                    readIcons: win.snapshot ? function() { return previewHost.readIcons(); } : null
                    cameraImage: win.snapshot && win.snapshot.doorbellImage || ""
                    cameras: win.sampleCameras(win.manyCameras ? Math.max(0,9-launcher.companionCameras.length) : 1)
                    cameraStream: win.snapshot && win.snapshot.cameraStream || ""
                }
                cameraPlayer: Qt.platform.os==="windows" ? Qt.resolvedUrl("PreviewCamera.qml") : Qt.resolvedUrl("../../app/camera/CameraPlayer.qml")
                launchParams: ({ focus: win.snapshot && win.snapshot.focus || '',
                                 afterUpdate: !!(win.snapshot && win.snapshot.restarted),
                                 activateType: Qt.application.arguments.indexOf('--control-center') >= 0 ? 'controlCenter' :
                                               Qt.application.arguments.indexOf('--settings') >= 0 ? 'settings' : '' })
                tvLanguage: win.snapshot ? win.snapshot.language : Qt.locale().name.replace('_', '-')
                tvRegion: win.snapshot && win.snapshot.region || 'US'
                tvTimeFormat: win.snapshot && win.snapshot.timeFormat || 'HH12'
                previewFrames: win.snapshot && win.snapshot.appFrames || ({})
                previewTasks: win.snapshot && win.snapshot.recentApps || []
                previewReturn: win.returnFromDemo
                onPreviewReloadRequested: {
                    if (!previewHost.reload(home.apps[home.selected] ? home.apps[home.selected].id : '', true)) home.previewResetFailed();
                }
                onPreviewResetRequested: {
                    if (action === 'restore') Qt.quit();
                    else if (!previewHost.previewReset()) home.previewResetFailed();
                }
                watchInventory: false
                installed: win.snapshot ? win.snapshot.installed : null
                shelfPlayer: typeof previewShelfCache !== 'undefined' ? Qt.resolvedUrl('PreviewShelf.qml') : ''
                shelfOverrides: Object.assign({}, typeof previewShelfCache !== 'undefined' ? previewShelfCache.feeds : {},
                                              launcher.sharedShelf)
                shelfFeedFile: win.snapshot && win.snapshot.shelfFeedFile || ''
                aerialPlayer: win.snapshot && Qt.platform.os==='windows' ? Qt.resolvedUrl('PreviewAerial.qml') : Qt.resolvedUrl('../../app/screensaver/aerials/AerialPlayer.qml')
                snoopyPlayer: Qt.resolvedUrl('PreviewAerial.qml')
                snoopySource: typeof previewSnoopy !== 'undefined' ? previewSnoopy : null
                saverDirectory: Qt.resolvedUrl('../../.preview/screensaver')
                downloadAerial: win.snapshot ? function(id,token){previewHost.downloadAerial(id,token);} : null
                customIcons: previewIcons.icons
                pointerEnabled: false
                focus: true
            }
        }
        onLoaded: if (!win.settingUp) item.forceActiveFocus()
    }

    onActiveFocusChanged: if (!activeFocus && home) home.cancelHomeGesture()

    // ---- Scripted steps ----
    property var steps: []
    function keyCode(name) {
        return { Center: Qt.Key_F2, Left: Qt.Key_Left, Right: Qt.Key_Right, Up: Qt.Key_Up, Down: Qt.Key_Down, Ok: Qt.Key_Return, Back: Qt.Key_Escape }[name];
    }
    Timer {
        id: runner
        interval: 10
        onTriggered: {
            if (!win.steps.length) { Qt.quit(); return; }
            var step = win.steps.shift(), kind = step.split(':')[0], arg = step.slice(kind.length + 1);
            interval = 10;
            if (kind === 'wait') interval = parseInt(arg, 10);
            else if (kind === 'keys') {
                arg.split(',').forEach(function (k) { driver.queue.push(k); });
                driver.start();
                interval = arg.split(',').length * 180 + 50;
            } else if (kind === 'js') { eval(arg); }
            else if (kind === 'menu') {
                // menu:3 = Quit / Edit / Delete (a running app), menu:2 = Edit / Delete, beside the selected app.
                var rows = [{ id: 'edit', label: Ui.text('Edit Home Screen'), glyph: 'edit' }, { id: 'delete', label: Ui.text('Delete App'), glyph: 'delete', red: true }];
                if (arg === '3') rows.unshift({ id: 'quit', label: Ui.text('Quit App'), glyph: 'quit' });
                home.menuApp = home.apps[home.selected];
                home.showMenu(rows);
                interval = 500;
            }
            else if (kind === 'shot' || kind === 'windowshot') {
                var path = arg;
                // Include overlay siblings in windowshot. Wait for the saved frame before the next input.
                var surface = kind === 'windowshot' ? win.Window.window.contentItem : home;
                if (!surface.grabToImage(function (result) {
                    if (!result.saveToFile(path)) { console.error('Could not save frame', path); Qt.exit(1); return; }
                    runner.start();
                })) { console.error('Could not capture frame', path); Qt.exit(1); }
                return;
            }
            start();
        }
    }
    Timer {
        id: driver
        interval: 180
        repeat: true
        property var queue: []
        onTriggered: {
            if (!queue.length) { stop(); return; }
            var k = queue.shift();
            if (k === 'Hold') { home.openAppMenu(); return; }
            var code = win.keyCode(k);
            // Straight into Home's key handlers (qmlscene has no key injection from scripts).
            if (!home.centerPress(code,false)) home.keyDown(code,false);
            if (!home.centerRelease(code,false)) home.keyUp(code,false);
        }
    }
    Component.onCompleted: {
        Ui.customFolder = previewCustomFolder
        if (snapshot) {
            Cat.DATA_DIR = snapshot.dataPath;
            Cat.INPUT_ICON_DIR = snapshot.dataPath + '/lg-inputs/light';
            if (snapshot.freshSetup) {
                Store.open();
            } else if (Store.get('previewSeed', '') !== snapshot.id) {
                Object.keys(snapshot.state).forEach(function(key) { Store.set(key, snapshot.state[key]); });
                Store.set('previewSeed', snapshot.id);
            } else if (snapshot.state.tmdb && Store.get('previewMediaRoot', '') !== snapshot.mediaRoot) {
                Store.set('tmdb', snapshot.state.tmdb);
            }
            if (!snapshot.freshSetup && Store.get('previewMediaRoot', '') !== snapshot.mediaRoot)
                Store.set('previewMediaRoot', snapshot.mediaRoot);
        }
        player.active = !settingUp;
        var env = Qt.application.arguments.filter(function (a) { return a.indexOf('--steps=') === 0; })[0];
        if (env) { steps = env.slice(8).split(' ').filter(function (s) { return s; }); runner.start(); }
    }
}
