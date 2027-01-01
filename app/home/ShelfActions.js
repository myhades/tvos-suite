// Instance script. Uses the IDs and imports of LauncherSession.qml.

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
    render();
}

function toggleTmdb() {
    if (!setPref('tmdbOff', !prefs.tmdbOff)) return;
    if (prefs.tmdbOff) {
        ++keyRead;
        ++tmdbRequest;
        tmdbAsked = false;
        tmdbKey = '';
        tmdbState = 'off';
    } else loadTmdbKey(true);
    armReveal();
    render();
}

function loadTmdbKey(changed) {
    var serial = ++keyRead;
    if (tmdbCheck) {
        tmdbTimeout.stop();
        tmdbCheck.abort();
        tmdbCheck = null;
    }
    if (changed) {
        ++tmdbRequest;
        tmdbAsked = false;
        tmdbKey = '';
    }
    var file = new XMLHttpRequest();
    function received(raw) {
        if (serial !== keyRead) return;
        var key = raw.trim();
        var validFormat = /^[0-9a-f]{32}$/i.test(key);
        if (!validFormat || prefs.tmdbOff) {
            tmdbKey = '';
            tmdbState = !raw ? 'missing' : validFormat ? 'off' : 'invalid';
            if (changed && !raw) {
                tmdbItems = {};
                tmdbDates = {};
                Store.set('tmdb:localized', null);
            }
            return;
        }
        tmdbState = 'checking';
        var check = new XMLHttpRequest();
        tmdbCheck = check;
        function finish(status) {
            if (serial !== keyRead || tmdbCheck !== check) return;
            tmdbTimeout.stop();
            tmdbCheck = null;
            var valid = false;
            if (status === 200) {
                try { valid = JSON.parse(check.responseText).success === true; } catch (e) {}
            }
            tmdbState = valid ? 'ready' : status === 401 ? 'invalid' : 'offline';
            if (tmdbState !== 'ready') return;
            tmdbKey = key;
            if (changed) {
                tmdbAsked = true;
                refreshTmdb();
            } else if (apps[shelfApp] && apps[shelfApp].tmdb && !revealTimer.running) reveal(shelfApp);
        }
        check.onreadystatechange = function() {
            if (check.readyState === XMLHttpRequest.DONE) finish(check.status);
        };
        check.open('GET', Tmdb.API + '/authentication?api_key=' + key);
        tmdbTimeout.restart();
        try { check.send(); } catch (e) { finish(0); }
    }
    file.onreadystatechange = function () {
        if (file.readyState === XMLHttpRequest.DONE) received(file.responseText || '');
    };
    file.open('GET', String(Ui.customFolder) + 'config/tmdb.key');
    try { file.send(); } catch (e) { received(''); }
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
        if (!ts || now - ts > shelfLibrary.retentionFor(id)) return;
        dates[id] = ts;
        items[id] = cache.items[id].slice(0, options.posterNumber);
        items[id].forEach(function (it) { if (it.logo) it.logo = Tmdb.pngLogo(it.logo); });
    });
    tmdbDates = dates;
    tmdbItems = items;
    // Serve available artwork immediately while a larger or newer catalogue is fetched.
    return Number(parts[2]) >= options.posterNumber && Object.keys(items).length > 0 &&
           Object.keys(cache.items).every(function(id){return now - dates[id] < Math.min(Tmdb.TTL,shelfLibrary.retentionFor(id)/2);});
}

function refreshTmdb() {
    if (prefs.tmdbOff || !tmdbKey) return;
    var options = localeOptions(), context = Locale.context(options), request = ++tmdbRequest;
    var discoveryApps = Cat.tmdbApps(candidates).filter(function (app) {
        return TopShelf.usesDiscovery(app, shelfOverrides[app.id], shelfLibrary.feeds[app.id], shelfViews[app.id]);
    });
    Tmdb.refresh(tmdbKey, discoveryApps, function (fresh, unavailable) {
        if (request !== tmdbRequest || context !== Locale.context(localeOptions())) return;
        fresh = fresh || {};
        var dates = {}, now = Date.now();
        Object.keys(fresh).forEach(function(id){dates[id]=now;});
        // A partial network failure must not evict another provider's usable posters.
        discoveryApps.forEach(function (app) {
            var id = app.id;
            if (!fresh[id] && tmdbItems[id] && now - tmdbDates[id] <= shelfLibrary.retentionFor(id)) {
                fresh[id] = tmdbItems[id]; dates[id] = tmdbDates[id];
            }
        });
        tmdbDates = dates;
        tmdbItems = fresh;
        Store.set('tmdb:localized', { dates: dates, context: context, items: fresh });
        render();
    }, options, function() { return request === tmdbRequest && !prefs.tmdbOff; });
}

function tmdbStyle(i) {
    var app = apps[i];
    var view = app && shelfViews[app.id];
    return view && view.items.length ? view.style : 'none';
}

function firstPicture(index) {
    var items = itemsOf(index);
    if (!items.length || tmdbStyle(index) === 'none') return '';
    return tmdbStyle(index) === 'row' ? items[0].card : items[0].backdrop;
}

function pictureReady(index) {
    var warm = surface && surface.pictures.itemAt(index < cols ? index : cols);
    return warm && warm.appIndex === index && warm.status === Image.Ready &&
           String(warm.source) === String(firstPicture(index));
}

function wallTexture(slot, index, url) {
    if (!surface || !url || index > 2) return null;
    var group = slot >= 0 ? slot : cols;
    var picture = index === 0 ? surface.pictures.itemAt(group) : surface.cards.itemAt(2 * group + index - 1);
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
    if (revealedId !== id) { revealedId = id; render(); }
}

function reveal(index) {
    if (index !== shelfApp || !apps[index]) return;
    if (!prefs.tmdbOff && !tmdbAsked && tmdbKey) { tmdbAsked = true; if (!cacheFresh || Cat.tmdbApps(candidates).some(function(a) {
        return !tmdbItems[a.id] && TopShelf.usesDiscovery(a, shelfOverrides[a.id], shelfLibrary.feeds[a.id], shelfViews[a.id]);
    })) refreshTmdb(); }
    showReadyPicture(index);
}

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

function render(turn) {
    if (!backdrop) return;
    style = editing ? dragScene.style : styleOf(shelfApp);
    if (style === 'none' && mode === 'shelf') setMode('home');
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
    var bridge = wrap && count > 2 && surface.rewind.status === Image.Ready &&
                 String(surface.rewind.source) === itemsOf(shelfApp)[1].backdrop;
    page = bridge ? 1 : next;
    pill = 0;
    render({ direction: wrap ? -1 : step, automatic: automatic, wrap: wrap, bridge: bridge });
}

function scheduleCarousel() {
    var items = itemsOf(shelfApp);
    if (!shelfVisible || editing || returningToDock || settings.open || shelfApp !== selected || mode !== 'home' || styleOf(shelfApp) !== 'carousel' ||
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
