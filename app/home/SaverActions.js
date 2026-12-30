// Instance script. Uses the IDs and imports of LauncherSession.qml.

function wakeScreenSaver(reason) {
    if (!saver.playing) return false;
    saver.stop(reason || 'input');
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

function showSaverDisabledNotice() {
    if (!settings.saverDisabledNotice || !settingsView || settingsView.transitioning) return;
    settings.saverDisabledNotice = false;
    saverMessage('There’s nothing to play. The screen saver won’t start automatically.');
}

function setSaverMinutes(minutes) {
    function save() {
        session.setPref('saverMinutes', minutes);
        if (settings.open) session.refreshSettings();
    }
    function compare() {
        if (session.nativeSaverMinutes > 0 && minutes >= session.nativeSaverMinutes) {
            confirmDialog.prepare(Ui.text('Use This Start Time?'),
                Ui.text('Your TV’s screen saver starts after %1 of inactivity and may appear before the tvOS Suite screen saver.', Ui.text('%1 Minutes', session.nativeSaverMinutes)),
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
        if (reply && reply.returnValue) session.nativeSaverMinutes = value > 0 ? value : 0;
        compare();
    });
}

function askDeleteAerial(id) {
    var title = id ? Ui.text('Delete “%1”?', saver.aerials.title(saver.aerials.entry(id))) :
                     Ui.text('Delete All Aerials?');
    var detail = id ? Ui.text('You can download this aerial again.') :
                      Ui.text('This will delete the downloaded aerials.');
    confirmDialog.prepare(title, detail, Ui.text('Delete'), 'destructive',
                          function() { saver.aerials.remove(id); });
    confirmDialog.present(false);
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
