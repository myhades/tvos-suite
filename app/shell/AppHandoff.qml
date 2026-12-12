import QtQuick 2.9
import "../ui"
import "../data/Catalog.js" as Cat

// Owns foreground history and the handoff between the switcher and app cover.
// Home provides only its current layout, inventory and platform actions.
QtObject {
    property Item home
    property Item transition
    property Item switcher
    readonly property bool nativeFrames: !!home && home.onTv && !home.previewReturn
    property var previewTasks: []
    property bool settingsVisited: false
    property double settingsVisit: 0
    function rememberSettings() {
        settingsVisited = true;
        if (home.previewReturn) rememberPreview(Cat.SETTINGS_ID);
        else settingsVisit = frameRecord('foreground').visit || 0;
    }

    function rememberPreview(id) {
        previewTasks = [id].concat(previewTasks.filter(function(previous) { return previous !== id; }));
    }
    readonly property string frameDirectory: 'file:///tmp/tvos-suite-app-frames/'
    property var systemFrames: ({})
    property double lastReturnVisit: 0
    function frameRecord(name) {
        if (!nativeFrames) return {};
        var request = new XMLHttpRequest();
        try {
            request.open('GET', frameDirectory + name + '.json', false);
            request.send();
            return JSON.parse(request.responseText) || {};
        } catch (e) { return {}; }
    }
    function knownFrame(id) {
        if (nativeFrames && /^[a-zA-Z0-9_.-]+$/.test(id)) {
            var image = frameRecord(id).image;
            if (image === id + '-0.jpg' || image === id + '-1.jpg') return frameDirectory + image;
        }
        var nativePath = frameRecord('recents')[id];
        return nativePath && nativePath.charAt(0) === '/' ? 'file://' + nativePath : (systemFrames[id] || '');
    }
    function readRecentFrame(serial, id) {
        home.call('luna://com.webos.service.recent/listRecents', {}, function (result) {
            if (transition.serial !== serial || !transition.app || transition.app.id !== id) return;
            if (!result || !Array.isArray(result.recentsAppList)) return;
            var row = result.recentsAppList.filter(function (entry) { return entry.appId === id; })[0];
            // customImageFilePath is package artwork, even when Recents shows it full-screen.
            var path = row && row.cardSnapShotFilePath || '';
            systemFrames[id] = path.charAt(0) === '/' ? 'file://' + path : path.indexOf('file:///') === 0 ? path : '';
            if (transition.phase !== 'closing') transition.recentImage = knownFrame(id);
        });
    }

    function handleTransitionKey(back, ok, homeKey, repeat) {
        if (!transition.drawsCard) return false;
        if (transition.phase === 'failed' && !repeat && (ok || back)) transition.acknowledge();
        else if (transition.covered && home.previewReturn && (back || homeKey)) home.previewReturn();
        return true;
    }

    function openExternal(id, dispatch, name, title, coverTarget) {
        var target = home.openingTarget(id);
        var app = target.app;
        var warm = nativeFrames && (frameRecord('running').apps || []).indexOf(id) >= 0;
        if (transition.open(app || {id:id, name:name || id}, target.tile, target.bounds, null, dispatch, coverTarget)) {
            transition.failureTitle = title || Ui.text('Unable to Open “%1”', name || Ui.appName(app) || id);
            if (warm) {
                transition.recentImage = knownFrame(id);
                readRecentFrame(transition.serial, id);
            }
        }
    }

    function returnCard() {
        if (transition.phase === 'closing' || transition.phase === 'opening') return;
        var record = frameRecord('foreground');
        var fresh = record.visit && record.visit !== lastReturnVisit;
        var entry = transition.covered && transition.app;
        if (fresh) {
            lastReturnVisit = record.visit;
            if (!entry || entry.id !== record.id)
                entry = home.appById[record.id] || { id: record.id };
        }
        if (!entry || home.nonCardTarget(entry.id)) return;
        transition.returnExternal(entry, knownFrame(entry.id), nativeFrames);
    }

    function taskInfo(id) {
        if (id === Cat.SETTINGS_ID)
            return {id:id, name:Ui.text('Launcher Settings'), art:home.launcherSettingsApp, settings:true};
        var app=home.appById[id], metadata=(home.installed || {})[id] || {};
        var preview=(transition.previewFrames || {})[id] || {};
        return { id:id, name:Ui.appName(app) || metadata.title || id,
                 art:app || {icon:metadata.tileIcon ? Cat.dataUrl(metadata.tileIcon) : '', color:metadata.iconColor},
                 image:home.previewReturn ? (preview.active || preview.launch || '') : knownFrame(id) };
    }
    function openRecentTasks(origin) {
        if (switcher.visible) { switcher.back(); return; }
        home.dismissCenterForTasks();
        var history = frameRecord('tasks');
        var ids = (home.previewReturn ? previewTasks : (history.apps || [])).slice();
        if (home.settingsOpenNow() && (!origin || origin === home.appId)) origin = Cat.SETTINGS_ID;
        if (settingsVisited && !home.previewReturn) {
            var visits = history.visits || {}, index = 0;
            while (index < ids.length && visits[ids[index]] > settingsVisit) ++index;
            ids.splice(index, 0, Cat.SETTINGS_ID);
        }
        if (origin && origin !== home.appId && !home.nonCardTarget(origin))
            ids=[origin].concat(ids.filter(function(v){return v!==origin;}));
        var rows=ids.filter(function(id){ return id!==home.appId && !home.nonCardTarget(id); }).map(taskInfo);
        rows.unshift({id:home.appId, name:'', icon:'', image:''});
        lastReturnVisit=frameRecord('foreground').visit || lastReturnVisit;
        if (transition.drawsCard) transition.cancel();
        if (home.settingsOpenNow()) home.closeSettings(true);
        home.away=false;
        switcher.present(rows,origin || home.appId);
        home.forceActiveFocus();
    }
    function resumeTask(entry) {
        if (entry.id===home.appId) { switcher.exitToHome(); return; }
        if (entry.settings) { switcher.expand(); return; }
        if (!home.previewReturn) home.launchCover.begin(entry.id);
        switcher.expand();
        if (home.previewReturn) return;
        var generation = home.launchCover.generation;
        home.requestAppLaunch({id:entry.id}, function(r) {
            if (home.launchCover.generation !== generation || (r && r.returnValue)) return;
            home.launchCover.release();
            switcher.reset(); home.reportFailure(Ui.text('Unable to Open “%1”',entry.name),r);
        });
    }
    function finishTaskExpansion(entry) {
        if (!entry || entry.id===home.appId) { switcher.reset(); return; }
        if (entry.settings) {
            home.resumeLauncherSettings();
            switcher.reset();
            return;
        }
        if (home.previewReturn || home.launchCover.engaged) {
            // Keep the resumed card underneath the switcher when it leaves.
            transition.adoptResumedTask(home.appById[entry.id] || entry, entry.image);
        }
        if (home.previewReturn) {
            rememberPreview(entry.id);
            home.away=true; switcher.reset();
        } else if (home.launchCover.engaged) home.launchCover.finishAnimation();
        else switcher.reset();
    }
    function recentCoverReleased() { if (switcher.exiting) switcher.reset(); }
}
