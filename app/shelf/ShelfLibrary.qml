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
    readonly property var views: TopShelf.collect(overrides, feeds, discovery, apps, limit, art, failedCards, language)
    function imageFailed(item, url) {
        if (!item || !item.fallbackCard || item.largeCard !== String(url) || failedCards[item.largeCard]) return;
        var failed = Object.assign({}, failedCards);
        failed[item.largeCard] = true;
        failedCards = failed;
    }
    property Timer poll: Timer {
        interval: 12000; running: !!String(library.feedFile); repeat: true; triggeredOnStart: true
        onTriggered: library.readFeed()
    }
    function readFeed() {
        if (reading || !String(feedFile)) return;
        reading = true;
        var req = new XMLHttpRequest();
        req.onreadystatechange = function () {
            if (req.readyState !== XMLHttpRequest.DONE) return;
            reading = false;
            var text = req.responseText;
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
        };
        req.open('GET', feedFile);
        try { req.send(); } catch (e) { reading = false; }
    }
    property Timer enrich: Timer { interval: 40; onTriggered: library.nextArtwork() }
    property Timer retry: Timer { interval: 300000; running: !!library.apiKey && library.fetchArtwork; repeat: true; onTriggered: library.enrich.restart() }
    onSelectedAppChanged: enrich.restart()
    onApiKeyChanged: enrich.restart()
    onFeedsChanged: enrich.restart()
    onFetchArtworkChanged: enrich.restart()
    onOverridesChanged: enrich.restart()
    onLimitChanged: enrich.restart()
    readonly property string artStoreKey: 'nativeShelfMatch:v4:' + language + (apiKey ? ':tmdb' : ':public')
    onArtStoreKeyChanged: restoreArtwork()
    Component.onCompleted: restoreArtwork()
    function restoreArtwork() {
        var cache = Store.get(artStoreKey, {});
        art = cache.art || {};
        checkedAt = cache.checkedAt || {};
        retriedAt = {};
        enrich.restart();
    }
    function nextArtwork() {
        var feed = feeds[selectedApp], view = views[selectedApp];
        if (busy || !apiKey || !fetchArtwork || !view || !feed || overrides[selectedApp] || !view.candidates) return;
        if (feed.matchLanguage === language) return; // The offline snapshot already resolved this feed.
        var now = Date.now();
        for (var i = 0; i < view.candidates.length; i++) {
            var candidate = view.candidates[i], item = candidate.item, key = candidate.key;
            var ttl = art[key] && art[key].tmdbId ? 7 * 86400000 : 86400000;
            if (now - (checkedAt[key] || 0) < ttl || now - (retriedAt[key] || 0) < 300000) continue;
            var lang = language, storeKey = artStoreKey;
            busy = true;
            retriedAt[key] = now;
            var finish = function (result) {
                busy = false;
                if (result !== null && artStoreKey === storeKey) {
                    var kept = {}, dates = {}, keys = Object.keys(checkedAt);
                    keys.sort(function (a,b) { return checkedAt[b] - checkedAt[a]; });
                    keys.slice(0,255).forEach(function (k) { kept[k] = art[k]; dates[k] = checkedAt[k]; });
                    kept[key] = result;
                    dates[key] = Date.now();
                    checkedAt = dates;
                    art = kept;
                    Store.set(storeKey, {art: kept, checkedAt: dates});
                }
                enrich.restart();
            };
            Tmdb.artworkFor(apiKey, item, lang, finish);
            return;
        }
    }
}
