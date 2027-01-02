.pragma library
/* Apps tvos-suite knows (display names, TMDB providers, the Top Shelf style), and the Home Screen arrangement rules.
   The icon pack index lists the bundled tiles and brand layers. The TV inventory supplies cached App Store and webOS icons.
   The first six apps form the Dock; only Dock apps show TMDB shows. */

var COLS = 6;

// Keep existing tile delegates alive when an app is moved, added or removed.
function syncAppModel(model, ids) {
    // Retire missing IDs first. Moving the first icon into a folder would
    // otherwise move every remaining delegate past that icon, one at a time.
    if (model.count) {
        var keep = Object.create(null);
        ids.forEach(function (id) { keep[id] = true; });
        for (var end = model.count; end > 0;) {
            var start = end;
            while (start > 0 && !keep[model.get(start - 1).aid]) --start;
            if (start < end) model.remove(start, end - start);
            end = start - 1;
        }
    }
    for (var i = 0; i < ids.length; ++i) {
        if (i < model.count && model.get(i).aid === ids[i]) continue;
        var j = i + 1;
        while (j < model.count && model.get(j).aid !== ids[i]) ++j;
        if (j < model.count) model.move(j, i, 1);
        else model.insert(i, {aid: ids[i]});
    }
}

var OWN_ID = 'io.github.myhades.tvossuite';
var APP_DIR = '/media/developer/apps/usr/palm/applications/' + OWN_ID;
var DATA_DIR = '/var/lib/tvos-suite';
var LOCAL_API = 'http://127.0.0.1:47991';
var BACKUP_DIR = '/media/internal/tvos_suite/backups';
// Transparent line artwork provided by webOS. Keep port branding and baked backgrounds out.
var INPUT_ICON_DIR = '/usr/palm/plugins/inputapps/assets/small/light';
var inputIcons = {
    hdmigeneric: 'HDMI', pc: 'Computer', gameconsole: 'Game Console', tv: 'TV',
    settopbox: 'Set-Top Box', hometheater: 'Home Theater', sound: 'Speaker',
    camera: 'Video Camera', mobile: 'Mobile Phone', satellite: 'Satellite',
    dvd: 'Disc', vcr: 'Cassette', usbcgeneric: 'USB-C', dpgeneric: 'DisplayPort'
};
function inputIcon(key) {
    return Object.prototype.hasOwnProperty.call(inputIcons, key) ? 'file://' + INPUT_ICON_DIR + '/' + key + '.png' : '';
}
var SETTINGS_ID = 'tvos-suite.settings';
var ESCAPE_ID = 'com.webos.app.home';
var APP_STORE_ID = 'com.webos.app.discovery';
var SEARCH_ID = 'com.webos.app.voice';

// Presentation defaults and initial Dock order. webOS determines the group of each installed app.
var KNOWN = [
    { id: 'netflix', name: 'Netflix', tmdb: 8, style: 'carousel' },
    // TMDB lists Prime Video as 9 in the US and 119 elsewhere: either one.
    { id: 'amazon', name: 'Prime Video', tmdb: '9|119', style: 'row' },
    { id: 'com.disney.disneyplus-prod', name: 'Disney+', tmdb: 337, style: 'carousel' },
    { id: 'hulu', name: 'Hulu', tmdb: 15, style: 'row' },
    { id: 'com.apple.appletv', name: 'Apple TV', tmdb: 350, style: 'carousel' },
    { id: 'youtube.leanback.v4', name: 'YouTube' },
    { id: 'com.wbd.stream', name: 'Max' },
    { id: 'com.peacock.tv', name: 'Peacock' },
    { id: 'com.apple.applemusic', name: 'Music' },
    { id: 'com.microsoft.xbox', name: 'Xbox' },
    { id: APP_STORE_ID, name: 'App Store' },
    { id: 'org.webosbrew.hbchannel', name: 'Homebrew' },
    // Built into tvos-suite, not a webOS app: opens the Settings screen.
    { id: SETTINGS_ID, name: 'Settings', tile: 'settings.png', shelf: ['#6e6e73', '#1c1c1e'], builtin: true }
];

function movable(app) { return !!app && !app.gap; }
// Streaming apps matched by their name (their webOS ids vary by country), for TMDB shows: name pattern -> provider.
var BY_TITLE = [
    { match: /^(jio ?hotstar|disney\+? ?hotstar|hotstar)$/i, tmdb: 2336, style: 'row' },
    { match: /^zee ?5$/i, tmdb: 232, style: 'row' },
    { match: /^sony ?liv$/i, tmdb: 237, style: 'row' }
];
function byTitle(id, title) {
    var name = String(title || '').trim();
    for (var i = 0; i < BY_TITLE.length; i++)
        if (BY_TITLE[i].match.test(name)) return { id: id, tmdb: BY_TITLE[i].tmdb, style: BY_TITLE[i].style };
    return { id: id };
}
// The apps TMDB shows are fetched for: the known ones, and installed ones matched by name.
function tmdbApps(installedApps) {
    var out = KNOWN.filter(function (a) { return a.tmdb; });
    (installedApps || []).forEach(function (a) { if (a.tmdb && !knownApp(a.id)) out.push({ id: a.id, tmdb: a.tmdb, style: a.style }); });
    return out;
}
function knownApp(id) { for (var i = 0; i < KNOWN.length; i++) if (KNOWN[i].id === id) return KNOWN[i]; return null; }
function inventory(text) {
    var parsed = JSON.parse(text);
    if (!parsed || !Array.isArray(parsed.apps)) return null;
    var map = {};
    parsed.apps.forEach(function (a) { map[a.id] = a; });
    return map;
}
function dataUrl(path) { return 'file://' + DATA_DIR + '/' + path; }

/* An app as the Home Screen draws it: the catalog entry (if any) plus what the TV says about it. `tile` is a
   full-bleed 5:3 picture; otherwise `icon` (the app's own icon) is drawn on `color`. `shelf` is a splash picture
   or a [from, to] gradient. */
function withArt(base, info, opts) {
    var app = {};
    for (var k in base) app[k] = base[k];
    info = info || {};
    opts = opts || {};
    if (!app.name) app.name = info.title || app.id;
    // Built-in files can be replaced in place. Refresh their Qt image-cache keys on request.
    var revision = opts.iconRevision ? '?rev=' + opts.iconRevision : '';
    function artworkUrl(path) { return (opts.artworkRoot || '') + path + revision; }
    if (base.id === OWN_ID) app.tile = 'launcher/tile.png';
    var artwork = opts.layers && opts.layers[base.id];
    app.color = info.iconColor || app.color || '#3a3c46';
    var custom = opts.customIcons && opts.customIcons[base.id];
    function customUrl(url, stamp) {
        return url + (stamp ? '?rev=' + stamp + '-' + (opts.iconRevision || 0) : revision);
    }
    if (custom && custom.icon) {
        delete app.tile;
        app.icon = customUrl(custom.icon, custom.iconStamp);
        if (custom.tile) app.gridIcon = customUrl(custom.tile, custom.iconStamp);
        app.iconSource = 'Custom';
        if (custom.background) { delete app.shelfIcon; app.shelf = customUrl(custom.background, custom.backgroundStamp); }
        else app.shelfIcon = app.gridIcon || app.icon;
        return app;
    }
    if (artwork && artwork.tile) {
        app.tile = artworkUrl(artwork.tile);
        app.tileSource = 'Built-in';
    } else if (app.tile) {
        app.tile = (opts.uiRoot || '') + app.tile + revision;
        app.tileSource = 'Built-in';
    } else if (opts.storeIcons && info.storeTile) {
        app.tile = dataUrl(info.storeTile);
        app.tileSource = 'App Store';
    }
    // Keep the system icon available if a banner fails to decode.
    if (info.tileIcon) app.icon = dataUrl(info.tileIcon);
    if (app.tileSource === 'Built-in') {
        if (app.id === APP_STORE_ID) app.tileGradient = 'store';
        if (app.id === SETTINGS_ID) app.tileGradient = 'settings';
    }
    if (artwork && artwork.planes) {
        app.planes = artwork.planes.map(artworkUrl);
        if (artwork.mark) app.brand = { colors: artwork.colors, mark: artworkUrl(artwork.mark) };
    }
    // 5:3 adaptation of the macOS 27 Spotlight magnifier and lens vectors.
    // The built-in layers yield to custom art, replacement packs and flat mode.
    if (app.id === SEARCH_ID && !artwork) {
        var searchRoot = (opts.uiRoot || '') + 'search/';
        if (opts.layers) app.planes = ['background', 'lens', 'magnifier'].map(function (layer) {
            return searchRoot + layer + '.png' + revision;
        });
        app.brand = { colors: ['#202020', '#101011'], mark: searchRoot + 'mark.png' + revision };
    }
    // The supplied Settings tile can also be used when its original planes are unavailable.
    if (app.id === SETTINGS_ID && opts.layers && !app.brand)
        app.brand = { colors: ['#202020', '#101011'],
                      mark: app.tile, flatMark: true };
    if (artwork && artwork.splash) app.shelf = artworkUrl(artwork.splash);
    if (custom && custom.background) { delete app.shelfIcon; delete app.brand; app.shelf = customUrl(custom.background, custom.backgroundStamp); }
    if (!app.shelf && info.tileBg) app.shelf = dataUrl(info.tileBg);
    if (!app.shelf) app.shelf = [app.color, '#0b0c0f'];
    return app;
}

/* Known apps that are installed, then other installed apps (new installs at the end), in the saved arrangement; the
   visible inputs share the app grid. store: { order, seen, hidden }. */
function arrange(installed, store, ownIds, opts) {
    opts = opts || {};
    var byId = {}, pool = [], sources = opts.sources || [], sourcePrefs = opts.sourcePrefs || {};
    var sourceIds = sources.map(function (d) { return d.id; });
    var savedOrder = store.order || [];
    KNOWN.forEach(function (a) {
        var info = installed && installed[a.id];
        if (!a.builtin && installed && (!info || (info.visible === false && a.id !== APP_STORE_ID))) return;
        var tile = withArt(a, info, opts);
        pool.push(tile);
    });
    if (installed) {
        store.seen = store.seen || {};
        Object.keys(installed).forEach(function (id) {
            var info = installed[id];
            var airplay = id === 'airplay';
            if (sourceIds.indexOf(id) >= 0 || id === ESCAPE_ID || (!info.visible && !airplay && id !== SEARCH_ID) || ownIds.indexOf(id) >= 0 || knownApp(id)) return;
            var base = byTitle(id, info.title);
            if (id === SEARCH_ID) {
                base.name = 'Search';
                base.tile = 'search.png';
                base.shelf = ['#6e6e73', '#1c1c1e'];
            }
            if (airplay) {
                // SAM's ordinary launch only starts the receiver. This endpoint opens its settings.
                base.open = 'luna://airplay.service/showAirplayPage';
                base.builtin = true;
                if (info.tileIcon) base.shelfIcon = dataUrl(info.tileIcon);
            }
            pool.push(withArt(base, info, opts));
        });
        pool.forEach(function (app) {
            if (app.id === SETTINGS_ID) return; // Local launcher action, outside the webOS inventory.
            // Keep LG's store in Apps. Artwork and TMDB presets do not override webOS classification.
            app.systemEntry = app.id !== APP_STORE_ID && (app.id === 'airplay' || app.id === SEARCH_ID || !!installed[app.id].systemApp);
            if (store.seen[app.id]) return;
            var placed = savedOrder.indexOf(app.id) >= 0 || (opts.folders || []).some(function (folder) {
                return folder.members.indexOf(app.id) >= 0;
            });
            store.seen[app.id] = app.systemEntry && !placed ? 'hidden' : 'shown';
        });
    }
    // Recent tasks can outlive a connection or a Home Screen placement.
    var inputs = {};
    function inputArtwork(id, label) {
        var pref = sourcePrefs[id] || {};
        var input = withArt({ id: id, name: pref.name || label, builtin: true, input: true },
                            installed && installed[id], opts);
        var icon = inputIcon(pref.icon);
        if (icon) {
            delete input.tile;
            delete input.planes;
            input.icon = input.shelfIcon = icon;
        }
        return input;
    }
    sources.forEach(function (source) {
        var pref = sourcePrefs[source.id] || {};
        var input = inputs[source.id] = inputArtwork(source.id, source.label);
        if (pref.mode !== 'Off' && (pref.mode === 'On' || source.connected)) pool.push(input);
    });
    Object.keys(sourcePrefs).forEach(function (id) {
        if (!inputs[id] && installed && installed[id]) inputs[id] = inputArtwork(id);
    });
    pool.forEach(function (a) { byId[a.id] = a; });
    var grouped = {};
    (opts.folders || []).forEach(function (folder) {
        var members = folder.members.map(function (id) { return byId[id]; }).filter(function (a) {
            return a && !a.folder && !grouped[a.id] && (a.input || !isHidden(a.id, store));
        });
        if (!members.length) return;
        members.forEach(function (a) { grouped[a.id] = true; });
        var tile = withArt({ id: folder.id, name: folder.name, folder: true, members: members, builtin: true }, null, opts);
        byId[tile.id] = tile;
        pool.push(tile);
    });
    var order = savedOrder.filter(function (id, i) { return byId[id] && savedOrder.indexOf(id) === i; });
    var all = order.map(function (id) { return byId[id]; }).concat(pool.filter(function (a) { return order.indexOf(a.id) < 0; }));
    return {
        inputs: inputs,
        candidates: all.filter(function (a) { return !a.input && !a.folder; }),
        apps: all.filter(function (a) { return !grouped[a.id] && (a.input || !isHidden(a.id, store)); })
    };
}

function isHidden(id, store) {
    return (store.hidden || []).indexOf(id) >= 0 || (store.seen && store.seen[id] === 'hidden');
}
