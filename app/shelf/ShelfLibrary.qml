import QtQuick 2.9
import "../data/TopShelf.js" as TopShelf
import "../data/Tmdb.js" as Tmdb
import "../data/Store.js" as Store

QtObject {
    id: library
    property var apps: []
    property var overrides: ({})
    property var discovery: ({})
    property var feeds: ({})
    property url feedFile: ''
    property bool tracking: true
    property int limit: 10
    property string language: 'en-US'
    property string apiKey: ''
    property bool fetchArtwork: true
    property string selectedApp: ''
    property var art: ({})
    property var failedCards: ({})
    property var checkedAt: ({})
    property var retriedAt: ({})
    property bool busy: false
    property string lastDocument: ''
    property string lastFeeds: ''
    property bool reading: false
    property bool readingImages: false
    function retentionFor(id) {
        var feed = overrides[id] || feeds[id];
        return (feed && feed.retentionHours || 168) * 3600000;
    }
    property bool diskCache: false
    property var localImages: ({})
    property string lastRequest: ''
    signal cacheRequested(string request)
    readonly property var current: TopShelf.collect(overrides, feeds, discovery, apps, limit, art, failedCards, language, !fetchArtwork)
    property var lastMatches: ({})
    property double cacheClock: Date.now()
    readonly property var projected: withPreviousMatches(current, lastMatches, cacheClock)
    function withPreviousMatches(raw, previous, now) {
        var result = Object.assign({},raw);
        Object.keys(previous).forEach(function(id) {
            var view = raw[id], saved = previous[id];
            if (view && !view.items.length && view.candidates && view.candidates.length &&
                    now - saved.date <= retentionFor(id) && !overrides[id] && feeds[id] && !feeds[id].customAdapter)
                result[id] = Object.assign({},view,{items:saved.items});
        });
        return result;
    }
    // Keep the last resolved wall while a different native recommendation list is being matched.
    property Timer saveMatches: Timer {
        interval: 800
        onTriggered: {
            var next = {}, now = Date.now();
            Object.keys(library.current).forEach(function(id) {
                var view = library.current[id], feed = library.feeds[id];
                if (view.usingFallback || !feed || feed.customAdapter || !TopShelf.filmFeed(feed,id) || library.overrides[id] || !view.candidates || !view.candidates.length) return;
                var date = view.items.reduce(function(t,item){return Math.max(t,library.checkedAt[item.artworkKey] || 0);},0);
                var saved = library.lastMatches[id];
                if (date && now-date <= library.retentionFor(id))
                    next[id] = {date:date,items:view.items};
                else if (saved && now-saved.date <= library.retentionFor(id))
                    next[id] = saved;
            });
            if (library.lastDocument && library.apps.length && JSON.stringify(next) !== JSON.stringify(library.lastMatches)) {
                library.lastMatches = next;
                Store.set(library.artStoreKey + ':walls',next);
            }
        }
    }
    onCurrentChanged: saveMatches.restart()
    readonly property var views: localize(projected, localImages)
    function localize(raw, images) {
        if (!Object.keys(images).length) return raw;
        var result = {};
        Object.keys(raw).forEach(function(id) {
            var view = Object.assign({},raw[id]);
            view.items = view.items.map(function(item) {
                var copy = Object.assign({}, item);
                ['card','backdrop','logo','fallbackCard'].forEach(function(k) {
                    if (images[item[k]]) copy[k] = images[item[k]];
                });
                return copy;
            });
            result[id] = view;
        });
        return result;
    }
    onProjectedChanged: if (diskCache && !requestTimer.running) requestTimer.restart()
    property Timer requestTimer: Timer {
        interval: 2000; running: library.diskCache
        onTriggered: {
            var paths = {};
            Object.keys(library.projected).forEach(function(id) {
                var view = library.projected[id];
                view.items.forEach(function(item) {
                    (view.kind === 'carousel' ? ['backdrop','logo'] : ['card','fallbackCard']).forEach(function(k) {
                        var url = item[k];
                        if (url && url.indexOf(Tmdb.IMG) === 0) paths[url.slice(Tmdb.IMG.length)] = true;
                    });
                });
            });
            var request = JSON.stringify({images:Object.keys(paths).sort()});
            if (library.lastDocument && library.apps.length && request !== library.lastRequest) {
                library.lastRequest = request;
                library.cacheRequested(request);
            }
        }
    }
    function imageFailed(item, url) {
        if (!item || !item.fallbackCard || item.largeCard !== String(url) || failedCards[item.largeCard]) return;
        var failed = Object.assign({}, failedCards);
        failed[item.largeCard] = true;
        failedCards = failed;
    }
    property Timer poll: Timer {
        interval: 12000; running: library.tracking && !!String(library.feedFile); repeat: true
        onTriggered: library.refreshFeed()
    }
    function refreshFeed() {
        if (!String(feedFile)) return;
        readFeed();
        if (diskCache) {
            readImages();
            if (!lastRequest) requestTimer.restart();
        }
    }
    property string lastImages: ''
    property int generation: 0
    function clearCachedMedia() {
        generation++;
        busy = reading = readingImages = false;
        lastDocument = lastFeeds = lastRequest = lastImages = '';
        feeds = {}; art = {}; checkedAt = {}; retriedAt = {};
        localImages = {}; failedCards = {}; lastMatches = {};
        saveMatches.stop(); requestTimer.stop();
    }
    function acceptImages(text) {
        if (!text || text === lastImages) return;
        try { localImages = JSON.parse(text); lastImages = text; } catch (e) {}
    }
    function readImages() {
        if (readingImages) return;
        readingImages = true;
        var epoch = generation, req = new XMLHttpRequest();
        req.onreadystatechange = function() {
            if (epoch !== generation || req.readyState !== XMLHttpRequest.DONE) return;
            acceptImages(req.responseText);
            readingImages = false;
        };
        req.open('GET', String(feedFile).replace(/shelf-content\.json$/, 'shelf-images.json'));
        try { req.send(); } catch (e) { readingImages = false; }
    }
    function acceptFeed(text) {
        if (!text || text === lastDocument) return;
        var doc;
        try { doc = JSON.parse(text); } catch (e) { return; }
        if (!doc || doc.version !== 1 || !doc.apps || typeof doc.apps !== 'object') return;
        lastDocument = text;
        var content = JSON.stringify(doc.apps);
        if (content === lastFeeds) return;
        lastFeeds = content;
        failedCards = {};
        feeds = doc.apps;
    }
    property bool reread: false
    function readFeed() {
        if (reading) { reread = true; return; }
        if (!String(feedFile)) return;
        reread = false;
        reading = true;
        var epoch = generation, req = new XMLHttpRequest();
        req.onreadystatechange = function () {
            if (epoch !== generation || req.readyState !== XMLHttpRequest.DONE) return;
            try { acceptFeed(req.responseText); }
            finally { reading = false; if (reread) readFeed(); }
        };
        req.open('GET', feedFile);
        try { req.send(); } catch (e) { reading = false; }
    }
    property Timer enrich: Timer { interval: 40; onTriggered: library.nextArtwork() }
    property Timer retry: Timer {
        interval: 300000; running: library.tracking && !!library.apiKey && library.fetchArtwork; repeat: true
        onTriggered: {
            library.cacheClock = Date.now();
            library.expireRetries(library.cacheClock);
            library.enrich.restart();
        }
    }
    function expireRetries(now) {
        Object.keys(retriedAt).forEach(function(key) {
            if (now - retriedAt[key] >= retry.interval || now < retriedAt[key]) delete retriedAt[key];
        });
    }
    onSelectedAppChanged: enrich.restart()
    onApiKeyChanged: enrich.restart()
    onFeedsChanged: enrich.restart()
    onFetchArtworkChanged: enrich.restart()
    onOverridesChanged: enrich.restart()
    onLimitChanged: enrich.restart()
    readonly property string artStoreKey: 'nativeShelfMatch:v4:' + language + (apiKey ? ':tmdb' : ':public')
    onArtStoreKeyChanged: restoreArtwork()
    Component.onCompleted: {
        restoreArtwork();
        refreshFeed();
    }
    function restoreArtwork() {
        var cache = Store.get(artStoreKey, {});
        lastMatches = Store.get(artStoreKey + ':walls', {});
        art = cache.art || {};
        checkedAt = cache.checkedAt || {};
        retriedAt = {};
        enrich.restart();
    }
    function nextArtwork() {
        var feed = overrides[selectedApp] || feeds[selectedApp], view = views[selectedApp];
        if (busy || !apiKey || !fetchArtwork || !view || !feed || !view.candidates) return;
        if (feed.matchLanguage === language) return; // The offline snapshot already resolved this feed.
        var now = Date.now(), retention = retentionFor(selectedApp);
        for (var i = 0; i < view.candidates.length; i++) {
            var candidate = view.candidates[i], item = candidate.item, key = candidate.key;
            var ttl = Math.min(retention / 2, art[key] && art[key].tmdbId ? 7 * 86400000 : 86400000);
            if (now - (checkedAt[key] || 0) < ttl || now - (retriedAt[key] || 0) < retry.interval) continue;
            var lang = language, storeKey = artStoreKey;
            busy = true;
            retriedAt[key] = now;
            var epoch = generation;
            var finish = function (result) {
                if (epoch !== generation) return;
                busy = false;
                var usable = result && result.tmdbId && result.backdrop;
                var keep = !usable && art[key] && art[key].tmdbId && Date.now()-checkedAt[key] <= retention;
                if (artStoreKey === storeKey && !keep && (result !== null || art[key])) {
                    var kept = {}, dates = {}, keys = Object.keys(checkedAt);
                    keys.sort(function (a,b) { return checkedAt[b] - checkedAt[a]; });
                    keys.slice(0,255).forEach(function (k) { kept[k] = art[k]; dates[k] = checkedAt[k]; });
                    if (result === null) {
                        delete kept[key]; delete dates[key];
                    } else {
                        kept[key] = result;
                        dates[key] = Date.now();
                    }
                    checkedAt = dates;
                    art = kept;
                    Store.set(storeKey, {art: kept, checkedAt: dates});
                }
                enrich.restart();
            };
            var token = apiKey;
            Tmdb.artworkFor(token, item, lang, finish, function(url, done) {
                if (token !== apiKey || !fetchArtwork) { finish(null); return; }
                Tmdb.getJSON(url, done);
            });
            return;
        }
    }
}
