.pragma library
/* Apps tvos-suite knows (display names, TMDB providers, the Top Shelf style), and the Home Screen arrangement rules.
   The icon pack index lists the bundled tiles and brand layers. The TV inventory supplies cached App Store and webOS icons.
   The first six apps form the Dock; only Dock apps show TMDB shows. */

var COLS = 6;

// Keep existing tile delegates alive when an app is moved, added or removed.
function syncAppModel(model, ids) {
    for (var i = 0; i < ids.length; ++i) {
        if (i < model.count && model.get(i).aid === ids[i]) continue;
        var j = i + 1;
        while (j < model.count && model.get(j).aid !== ids[i]) ++j;
        if (j < model.count) model.move(j, i, 1);
        else model.insert(i, {aid: ids[i]});
    }
    if (model.count > ids.length) model.remove(ids.length, model.count - ids.length);
}

var OWN_ID = 'com.myhades.tvossuite';
var APP_DIR = '/media/developer/apps/usr/palm/applications/' + OWN_ID;
var DATA_DIR = '/var/lib/tvos-suite';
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
    var artwork = opts.layers && opts.layers[base.id];
    app.color = info.iconColor || app.color || '#3a3c46';
    var custom = opts.customIcons && opts.customIcons[base.id];
    if (custom && custom.icon) {
        delete app.tile;
        app.icon = custom.icon + revision;
        app.iconSource = 'Custom';
        if (custom.background) { delete app.shelfIcon; app.shelf = custom.background + revision; }
        else app.shelfIcon = app.icon;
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
    if (!app.tile && info.tileIcon) app.icon = dataUrl(info.tileIcon);
    if (app.tileSource === 'Built-in') {
        if (app.id === APP_STORE_ID) app.tileGradient = 'store';
        if (app.id === SETTINGS_ID) app.tileGradient = 'settings';
    }
    if (artwork && artwork.planes) {
        app.planes = artwork.planes.map(artworkUrl);
        if (artwork.mark) app.brand = { colors: artwork.colors, mark: artworkUrl(artwork.mark) };
    }
    // The supplied Settings tile can also be used when its original planes are unavailable.
    if (app.id === SETTINGS_ID && opts.layers && !app.brand)
        app.brand = { colors: ['#202020', '#101011'],
                      mark: app.tile, flatMark: true };
    if (artwork && artwork.splash) app.shelf = artworkUrl(artwork.splash);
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
            if (sourceIds.indexOf(id) >= 0 || id === ESCAPE_ID || (!info.visible && !airplay) || ownIds.indexOf(id) >= 0 || knownApp(id)) return;
            var base = byTitle(id, info.title);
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
            app.systemEntry = app.id !== APP_STORE_ID && (app.id === 'airplay' || !!installed[app.id].systemApp);
            if (store.seen[app.id]) return;
            var placed = savedOrder.indexOf(app.id) >= 0 || (opts.folders || []).some(function (folder) {
                return folder.members.indexOf(app.id) >= 0;
            });
            store.seen[app.id] = app.systemEntry && !placed ? 'hidden' : 'shown';
        });
    }
    sources.forEach(function (source) {
        var pref = sourcePrefs[source.id] || {};
        if (pref.mode === 'Off' || (pref.mode !== 'On' && !source.connected)) return;
        var input = withArt({ id: source.id, name: pref.name || source.label, builtin: true, input: true },
                            installed && installed[source.id], opts);
        var icon = inputIcon(pref.icon);
        if (icon) {
            delete input.tile;
            delete input.planes;
            input.icon = input.shelfIcon = icon;
        }
        pool.push(input);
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
        candidates: all.filter(function (a) { return !a.input && !a.folder; }),
        apps: all.filter(function (a) { return !grouped[a.id] && (a.input || !isHidden(a.id, store)); })
    };
}

function isHidden(id, store) {
    return (store.hidden || []).indexOf(id) >= 0 || (store.seen && store.seen[id] === 'hidden');
}
