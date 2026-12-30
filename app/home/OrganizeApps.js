// Instance script. Uses the IDs and imports of LauncherSession.qml.

function startVisualEdit() {
    if (editing) finishEditing();
    closeSettings(true);
    visualEdit = true;
    pressTimer.stop(); holdTimer.stop(); pressTarget = '';
    setMode('grid');
    render();
}

function placeEditApp(index) {
    if (!Cat.movable(apps[index])) return;
    moveGrabbedApp(index);
    finishEditing();
}

function moveGrabbedApp(index) {
    var from = selected, entersDock = row(from) > 0 && row(index) === 0;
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
    render();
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

function deletable(app) {
    var info = installed && installed[app.id];
    return !!info && !app.builtin && !info.systemApp && app.id.indexOf('com.webos.') !== 0 && app.id !== 'airplay';
}

function openAppMenu(fromHold) {
    var app = contextApp();
    if (!app || app.gap || confirmDialog.blocking) return;
    menuApp = app;
    if (fromHold && menuRequest && menuRequest.app === app) {
        if (menuRequest.rows) showMenu(menuRequest.rows);
        return;
    }
    readMenu(app);
}

function readMenu(app) {
    var request = {app:app, rows:null};
    menuRequest = request;
    call('luna://com.webos.applicationManager/running', {}, function (r) {
        if (menuRequest !== request) return;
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
        request.rows = rows;
        if (menuApp === app) showMenu(rows);
        else if (holdTimer.running && !appMenu.visible && contextApp() === app) appMenu.rows = rows;
    });
}

function showMenu(rows) {
    appMenu.rows = rows;
    appMenu.index = 0;
    var t = folderGrid.shown ? folderGrid.tileAt(folderGrid.selected) : tileAt(selected);
    var p = t ? t.mapToItem(session, t.width / 2, t.height / 2) : Qt.point(960, 540);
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
    menuRequest = null;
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
    } else if (row.id === 'quit') {
        closeMenu(true);
        quitApp(app);
    } else if (row.id === 'delete') {
        if (access.blocked("deleteApps")) {
            closeMenu();
            access.prompt("verify",function(){presentDelete(app,false);});
            return;
        }
        askDelete(app, true);
        closeMenu();
        if (!appMenu.visible) confirmDialog.present(true);
    } else closeMenu();
}

function askDelete(app, afterMenu) {
    access.guard("deleteApps",function(){presentDelete(app,afterMenu);});
}

function presentDelete(app, afterMenu) {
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
