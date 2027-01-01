// Instance script. Uses the IDs and imports of LauncherSession.qml.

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
    var a = tile.mapToItem(session, 0, 0);
    var b = tile.mapToItem(session, tile.width, tile.height);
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
    if (mode !== 'shelf' || style !== 'row' || settings.open || !surface || surface.shelves.current < 0) return null;
    var face = surface.faceAt(surface.shelves.current);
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

function prepareReturn(owner, image) {
    var url = handoff.returnImage(owner, image);
    if (appMotion.covered) appMotion.recentImage = url;
    return url;
}

function becameActive() {
    if (recentTasks.visible) return;
    if (away || returningFromHandoff) {
        activatedFromAppAt = Date.now();
        away = false;
        handoff.returnCard();
    }
    refreshMedia();
}

function replayArrival() {
    if (appMotion.drawsCard || settings.open || folderGrid.blocking || controlCenter.blocking) return;
    if (mode !== 'home') openAt(0);
    arrival.replay();
}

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
        return Ui.text('Try again later.');
    if (/not installed|app.*(?:not found|does not exist|doesn.t exist)|no such app|cannot find (?:the )?app/i.test(reason))
        return Ui.text('This app isn’t installed.');
    return '';
}

function reportFailure(title, result, earlierResult) {
    confirmDialog.alert(title, serviceErrorDetail(result) || serviceErrorDetail(earlierResult) || Ui.text('Try again later.'));
}

function nonCardTarget(id) {
    if (id === Cat.ESCAPE_ID || id === Cat.SEARCH_ID || id === 'com.palm.app.settings' || id === 'com.webos.app.quicksettings' || id === 'airplay') return true;
    var type = String((installed && installed[id] || {}).defaultWindowType || '').toLowerCase();
    return !!type && type !== 'card' && type !== '_webos_window_type_card';
}

function openTarget(id, name, request, systemTarget, coverTarget) {
    access.guardApp(id,function(){startTarget(id,name,request,systemTarget,coverTarget);});
}

function startTarget(id, name, request, systemTarget, coverTarget) {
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
                serviceErrorDetail(result) || serviceErrorDetail(earlier) || Ui.text('Try again later.'), away);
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

function accessDestination(name) {
    return name==="restrictions" || name==="restrictionsOff" || typeof name==="string" && name.indexOf("lockedApp:")===0;
}

function openAccess(name,external) {
    if (external) { appMotion.cancel(); away=false; }
    if (recentTasks.visible) recentTasks.item.reset();
    if (name==="restrictionsOff") {
        if (access.enforced) access.prompt("off",function(){
            if (currentSettingsPage==="restricted-apps") HomeSettingsActions.leaveRestrictions();
        });
    } else if (name==="restrictions") {
        if (currentSettingsPage==="restrictions") return;
        function enter() { HomeSettingsActions.openRestrictions(external); }
        if (access.enforced) access.prompt("verify",enter); else enter();
    } else {
        var id=name.slice(10);
        if (access.lockedApp(id)) {
            var app=candidates.find(function(candidate){return candidate.id===id;});
            launch(app || {id:id,name:id});
        }
    }
}

function openCenterDestination(destination, fromExternal) {
    if (destination==="search" && access.lockedApp(Cat.SEARCH_ID)) destination="lockedApp:"+Cat.SEARCH_ID;
    if (accessDestination(destination)) {
        if (fromExternal && !previewReturn)
            call('luna://com.webos.applicationManager/launch',{id:appId,params:{activateType:destination,t:Date.now()}});
        else openAccess(destination,fromExternal);
        return;
    }
    if (destination === 'addProfile') {
        if (fromExternal && !previewReturn)
            call('luna://com.webos.applicationManager/launch',{id:appId,params:{activateType:'addProfile',t:Date.now()}});
        else showProfiles(false,-1);
        return;
    }
    if (destination === 'ethernet' || destination === 'accessibility') {
        var network = destination === 'ethernet';
        if (fromExternal && !previewReturn)
            call('luna://com.webos.applicationManager/launch',{id:appId,params:{activateType:network ? 'network' : 'accessibility',t:Date.now()}});
        else openSettingsSection(fromExternal || away,network ? 'network' : 'ax:main');
        return;
    }
    // webOS 12's voice overlay defaults to Universal Search without activateType.
    if (destination === 'search') {
        launchTarget(Ui.text('Search'), {id:Cat.SEARCH_ID});
        return;
    }
    var panel = {
        game: {id:'com.palm.app.settings', params:{target:'ConnectBluetooth'}}
    }[destination];
    if (panel) requestAppLaunch(panel, function(result) {
        if (!result || !result.returnValue) session.openTvSettings();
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
        if (!onTv || !prefs.settingsDestination || prefs.settingsDestination === 'Launcher Settings') openSettings();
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

function relaunch(p) {
    if (operationLocked) return;
    p = p || {};
    if (p.activateType === 'home' && passive.cancelSleep()) return;
    if (wakeScreenSaver('relaunch')) return;
    backSaverDelay.stop();
    if (aerialChooser) aerialChooser.opened=false;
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
    if (accessDestination(p.activateType)) { openAccess(p.activateType, true); return; }
    if (p.activateType === 'network' || p.activateType === 'accessibility') {
        openSettingsSection(true,p.activateType==='network' ? 'network' : 'ax:main'); return;
    }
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
    if (p.activateType === 'addProfile') { showProfiles(false,-1); return; }
    if (p.activateType === 'home' && pickerPending) Qt.callLater(offerProfiles);
    if (p.activateType === 'settings') { if (!settings.open) openSettings(); return; }
    if (settings.open) {
        if (!wasAway && !p.focus && appMotion.destination === settingsView) { closeSettings(); return; }
        closeSettings(true);
    }
    if (appMotion.phase === 'closing') return;
    var f = launchFocus(p);
    if (!returningToMember) openAt(f >= 0 ? f : wasAway ? selected : 0);
}
