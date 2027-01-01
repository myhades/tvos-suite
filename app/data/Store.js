.pragma library
/* Launcher settings and artwork metadata are cached in memory and written
   through to kv. Daily logs live outside the preferences database. */
.import QtQuick.LocalStorage 2.0 as Sql

// The database also holds localized poster and matching caches. Reading a
// preference must not pull every language's artwork metadata into the UI.
var db = null, cache = Object.create(null);

function open() {
    if (db) return;
    try {
        db = Sql.LocalStorage.openDatabaseSync('tvos-suite', '1.0', 'tvos-suite', 2000000);
        db.transaction(function (tx) {
            tx.executeSql('CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT)');
        });
    } catch (e) { db = null; }
}

function get(key, fallback) {
    if (!(key in cache)) {
        open();
        if (db) {
            try {
                db.readTransaction(function (tx) {
                    // Fetch the device-local flags alongside prefs, without extra startup transactions.
                    var rs = tx.executeSql(key === "prefs" ? "SELECT k,v FROM kv WHERE k IN (?, 'analyticsMode', 'homeChooserSeen', 'accessEnabled', 'accessRules', 'shelfGuide')" :
                                           "SELECT k,v FROM kv WHERE k = ?", [key]);
                    cache[key] = undefined;
                    if (key === "prefs") cache.analyticsMode = cache.homeChooserSeen = cache.accessEnabled = cache.accessRules = cache.shelfGuide = undefined;
                    for (var i = 0; i < rs.rows.length; ++i) {
                        var row = rs.rows.item(i);
                        try { cache[row.k] = JSON.parse(row.v); } catch (e) { cache[row.k] = undefined; }
                    }
                });
            } catch (e) { return fallback; }
        }
    }
    return cache[key] === undefined ? fallback : cache[key];
}

// Switch the active Home layout and the profile that owns it together.
function switchLayout(values) {
    open();
    if (!db) return false;
    var keys=Object.keys(values);
    try {
        db.transaction(function(tx) {
            keys.forEach(function(k) {
                tx.executeSql("INSERT OR REPLACE INTO kv(k,v) VALUES (?,?)",[k,JSON.stringify(values[k])]);
            });
        });
    } catch (e) { return false; }
    keys.forEach(function(k){cache[k]=values[k];});
    return true;
}

function set(key, value) {
    var values = {};
    values[key] = value;
    return switchLayout(values);
}

// The passcode worker committed the device-local flag in the same transaction.
function accessChanged(enabled) { cache.accessEnabled = enabled; }

// Separate from portable prefs. The sharing level applies only to this device.
function analyticsMode() {
    var mode = get("analyticsMode","off");
    return mode === "full" || mode === "limited" ? mode : "off";
}

// A queued batch must not survive even a rapid Full -> Off -> Full change.
function analyticsEpoch() { return get("analyticsEpoch",0); }

// The diagnostics worker commits consent and log deletion together.
function analyticsChanged(mode, epoch) {
    cache.analyticsEpoch = epoch;
    cache.analyticsMode = mode;
}

function reloadSetup() {
    // The device maintenance worker committed these choices in another connection.
    db = null;
    cache = Object.create(null);
    open();
    set("shelfGuide", {started:Date.now(), opens:0});
}

// Device-local, independent of profiles and portable settings. Existing installs
// without a setup timestamp start the three-day window on their first Home.
function shelfGuide() {
    var guide = get("shelfGuide", null);
    if (!guide) {
        guide = {started:Date.now(), opens:0};
        set("shelfGuide", guide);
    }
    return guide;
}

function showShelfInstruction() {
    var guide = shelfGuide();
    return guide.opens < 3 && (!guide.opens || Date.now() - guide.started < 3 * 86400000);
}

function recordShelfEntry() {
    var guide = shelfGuide();
    if (guide.opens < 3)
        set("shelfGuide", {started:guide.started, opens:guide.opens + 1});
}

function forgetMedia() {
    Object.keys(cache).forEach(function(k) {
        if (k === 'tmdb' || k.indexOf('tmdb:') === 0 || k.indexOf('nativeShelfMatch:') === 0) cache[k] = undefined;
    });
}
