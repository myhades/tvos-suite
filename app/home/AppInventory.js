// Instance script. Uses the IDs and imports of LauncherSession.qml.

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

function setHidden(id, hide) {
    var hidden = Store.get('hidden', []).filter(function (h) { return h !== id; }), seen = Store.get('seen', {}) || {};
    if (hide) hidden.push(id);
    var changes = {hidden:hidden};
    if (!hide && seen[id] === 'hidden') {
        changes.seen = Object.assign({}, seen);
        changes.seen[id] = 'shown';
    }
    if (!Store.switchLayout(changes)) preferenceFailed();
}

function updateApps(animateLayout, prepared, switchingProfile) {
    // The desktop demo can use KNOWN without an inventory. On the TV
    // avoid constructing that temporary grid only to replace it on disk read.
    if (watchInventory && !installed && !inventoryReadOnce) return;
    if (profileExit.running && !switchingProfile) {
        profileExit.prepared = null;
        return;
    }
    if (pendingMove && moveExit.running) return;
    var focusId = apps[selected] && apps[selected].id, shelfId = apps[shelfApp] && apps[shelfApp].id;
    var st = storeState();
    // arrange() records newly discovered apps in place. Re-reading icon
    // packs and input metadata shouldn't commit the same SQLite row.
    var savedSeen = installed && JSON.stringify(st.seen);
    var r;
    if (prepared && prepared.icons === customIcons && appId === Cat.OWN_ID) {
        st.seen = prepared.seen;
        r = prepared.layout;
    } else {
        r = Cat.arrange(installed, st, [appId, Cat.OWN_ID], { storeIcons: prefs.storeIcons !== false,
            iconRevision: iconResourceRevision,
            sources: sources, sourcePrefs: prefs.sources, folders: prefs.folders,
            uiRoot: Qt.resolvedUrl("../../assets/ui/").toString(), artworkRoot: iconPackRoot.toString(), customIcons: customIcons, layers: prefs.layeredArtwork === false ? null : iconPackApps });
    }
    if (installed && JSON.stringify(st.seen) !== savedSeen) Store.set('seen', st.seen);
    if (switchingProfile) {
        profileExit.stop();
        profileExit.prepared = null;
        profileDepartures = null;
    }
    if (switchingProfile && animateLayout) {
        var leaving = Object.create(null);
        apps.forEach(function (a) { leaving[a.id] = true; });
        r.apps.forEach(function (a) { delete leaving[a.id]; });
        profileDepartures = leaving;
        if (Object.keys(leaving).length) {
            profileExit.prepared = {icons: customIcons, seen: st.seen, layout: r};
            profileExit.start();
            return;
        }
    }
    if (animateLayout) {
        layoutSettle.profileChange = !!profileDepartures;
        layoutSettle.restart();
    }
    apps = r.apps;
    inputById = r.inputs;
    candidates = r.candidates;
    var byId = {};
    apps.forEach(function (a) { byId[a.id] = a; });
    // Reset the reference before changing the tile's data. Removing the
    // last member unloads its FolderGrid synchronously.
    if (activeFolder && !byId[activeFolder.folderId]) activeFolder = null;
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
    syncTiles(ids);
    if (editing && ids.indexOf(focusId) < 0) dragScene = null;
    var last = Math.max(0, apps.length - 1);
    if (switchingProfile || profileDepartures) {
        profileDepartures = null;
        if (apps.length) return openAt(0);
    }
    selected = ids.indexOf(focusId) >= 0 ? ids.indexOf(focusId) : Math.min(selected, last);
    shelfApp = ids.indexOf(shelfId) >= 0 ? ids.indexOf(shelfId) : Math.min(shelfApp, last);
    if (mode !== 'shelf') mode = row(selected) > 0 ? 'grid' : 'home';
    render();
}

function finishInventoryRead() {
    if (inventoryReadOnce) return;
    inventoryReadOnce = true;
    if (!installed) updateApps();
    var index = launchFocus(launchParams || {});
    if (index >= 0) openAt(index);
    else armReveal();
}

function readApps() {
    if (!watchInventory) return;
    var sequence = ++inventoryRead;
    var xhr = new XMLHttpRequest();
    xhr.onreadystatechange = function () {
        if (xhr.readyState !== XMLHttpRequest.DONE || sequence !== inventoryRead) return;
        try {
            var text = xhr.responseText;
            if (!text || text === appsText) return;
            var map;
            try { map = Cat.inventory(text); } catch (e) { return; }
            if (!map) return;
            appsText = text;
            receiveInventory(map);
            if (settings.open) refreshSettings();
        } finally { finishInventoryRead(); }
    };
    xhr.open('GET', 'file://' + Cat.DATA_DIR + '/apps.json');
    try { xhr.send(); } catch (e) { finishInventoryRead(); }
}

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
