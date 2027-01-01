// Instance script. Uses the IDs and imports of LauncherSession.qml.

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

function refreshRunning() {
    call('luna://com.webos.applicationManager/running', {}, function (r) {
        runningIds = ((r && r.running) || []).map(function (a) { return a.id; });
        if (settings.open) refreshSettings();
    });
}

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

function quitApp(app) {
    var name = Ui.appName(app);
    call('luna://com.webos.applicationManager/closeByAppId', { id: app.id }, function (r) {
        if (!r || r.returnValue !== true) reportFailure(Ui.text('Unable to Quit “%1”', name), r);
        if (settings.open) refreshRunning();
    });
}

function refreshSettings(direction) {
    var level = settings.stack[settings.stack.length - 1];
    // A device response can arrive before Settings has ever been opened.
    if (!level) return;
    if (direction && /^(about|maintenance|backups|airplay-home|speaker-component|updates)$/.test(level.page))
        maintenancePages.loadInfo(level.page);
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
    if (pg.fontList && direction > 0) {
        var family = pg.rows.findIndex(function(row) { return row.checked; });
        if (family >= 0) level.index = family;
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
    if (previewReturn) checked({component:maintenancePages.installed});
    else maintenanceRequest('info', {page:'airplay'}, checked);
}

function openRestrictions(external) {
    if (!settingsHost.ensure()) return;
    openPage("restrictions",external);
    var index=settingsPages.pageFor("preferences").rows.findIndex(function(r){return r.page==="restrictions";});
    settings.stack=[{page:"top",index:0},{page:"preferences",index:index},{page:"restrictions",index:0}];
    refreshSettings();
}

function openSettingsSection(external, section) {
    if (external) { appMotion.cancel(); away=false; settings.open=false; }

    if (currentSettingsPage===section || !settingsHost.ensure()) return;
    openPage(section,external);
    var index=settingsPages.pageFor('top').rows.map(function(r){return r.page;}).indexOf(section);
    settings.stack=[{page:'top',index:index},{page:section,index:0}];
    refreshSettings(0);
}

function prepareSettingsTask(id) {
    // Only a new task or an explicit section shortcut replaces the navigation stack.
    if (id !== 'top' || !handoff.settingsVisited || !settings.stack.length) {
        settingsView.reset(id);
        settings.stack = [{ page: id, index: 0 }];
    }
    handoff.rememberSettings();
    var page = settings.stack[settings.stack.length - 1].page;
    if (/^(about|maintenance|backups|airplay-home|speaker-component|updates)$/.test(page)) maintenancePages.loadInfo(page);
}

function resumeLauncherSettings() {
    if (!settingsHost.ensure()) return;
    prepareSettingsTask('top');
    settingsFade.animated = false;
    settings.open = true;
    carouselTimer.stop();
    appMotion.adoptSettings(launcherSettingsApp, settingsView);
    refreshSettings();
}

function openPage(id,forceFree) {
    if (!settingsHost.ensure()) return;
    prepareSettingsTask(id);
    if (!settings.open) navigationFeedback.applicationStep(true);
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

// Do not retain an authorized restrictions page in the Settings task.
function leaveRestrictions() {
    maintenancePages.lockSharing();
    var at=settings.stack.findIndex(function(level){return level.page==="restrictions" || level.protectedChoice;});
    if (at<=0) return;
    settings.stack=settings.stack.slice(0,at);
    if (settings.open) refreshSettings();
}

function closeSettings(instant) {
    if (!settings.open) return;
    settings.saverDisabledNotice = false;
    if (!instant) navigationFeedback.applicationStep(false);
    if (instant && appMotion.destination === settingsView) appMotion.cancel();
    var animates = !instant && appMotion.destination === settingsView &&
                   appMotion.returnHome();
    settingsFade.animated = !instant && !animates;
    if (settings.stack.length)
        settings.stack[settings.stack.length - 1].scrollOffset = settingsView.currentPanel.scrollDestination;
    settings.open = false;
    leaveRestrictions();
    render();
}

function settingsKey(key, back) {
    if (operationLocked) return true;
    var field = settingsView.page.adjustment;
    if (field && !back && !settingsView.transitioning) {
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            var range = Accessibility.range(field);
            var current = Accessibility.options[field] || range.initial;
            var value = Math.max(range.min, Math.min(range.max, current + (key===Qt.Key_Left ? -range.step : range.step)));
            if (value !== current) setAccessibility(field, value, true);
        }
        return true;
    }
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
        var rule=info.restriction;
        var check = info.page==="restrictions" && access.enforced || rule && access.blocked(rule);
        if (check) access.prompt("verify",function(){
            if (settings.open && settings.stack[settings.stack.length-1]===level) activateRow(info,level);
        });
        else activateRow(info,level);
    }
    return true;
}

function activateRow(info,level) {
    if (info.page) {
        if (level.page === 'apps' || level.page === 'lg-apps') level.returnPage = info.page;
        settings.stack = settings.stack.concat([{ page: info.page, index: 0 }]);
        refreshSettings(1);
        if (info.page === 'apps' || info.page.indexOf('app:') === 0) refreshRunning();
    }
    else if (info.choices) {
        settings.stack = settings.stack.concat([{ page: 'choice:' + level.page + ':' + level.index,
            parentPage: level.page, parentIndex: level.index, choiceOrder: info.choices.slice(),
            protectedChoice: !!info.restriction && access.blocked(info.restriction),
            index: Math.max(0, info.choices.indexOf(info.current)) }]);
        refreshSettings(1);
    }
    else if (info.pick) {
        if (info.checked) return true;
        info.pick();
        if (level.parentPage === "ax:display") return settingsKey(Qt.Key_Back, true);
        refreshSettings();
    }
    else if (info.input) nameDialog.edit(info.input.text, info.input.limit, info.input.save,
                                               info.input.title || info.label, info.note, info.input.numeric);
    else if (info.act) info.act();
}

function nextSolarEvent(value, fallbackHour, now) {
    if (typeof value === "number" && value > now && value - now <= 26*3600000) return value;
    var fallback = new Date(now);
    fallback.setHours(fallbackHour, 0, 0, 0);
    if (fallback.getTime() <= now) fallback.setDate(fallback.getDate()+1);
    return fallback.getTime();
}

function togglePrivacy() {
    if (privacySaving) return;
    if (!onTv || previewReturn) {
        if (!previewAdapter) return;
        privacySaving = true;
        previewAdapter.togglePrivacy();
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

function cameraFocusSound(x) {
    if (!navigationFeedback.silent && navigationFeedback.player)
        navigationFeedback.focusSound("focus_change_small", x);
}
