// Instance script. Uses the IDs and imports of LauncherSession.qml.

function regionLabel(code) {
    return code === 'auto' ? Ui.text('Automatic (%1)', Regions.name(Regions.code(tvRegion) || 'US', Ui.language)) : Regions.name(code, Ui.language);
}

function applyLocale() {
    var context = Locale.context(localeOptions());
    if (shelfLibrary && context !== tmdbContext) {
        tmdbContext = context;
        tmdbRequest++; // Discard replies still in flight for the previous locale.
        tmdbItems = {};
        tmdbDates = {};
        tmdbAsked = false;
        cacheFresh = loadCache();
        render();
        armReveal();
    }
    if (settings.open) refreshSettings();
}

function formatClock(date) {
    var hours = date.getHours(), minutes = date.getMinutes();
    var time = (Locale.use12Hour(prefs, tvTimeFormat) ? (hours % 12 || 12) : (hours < 10 ? '0' : '') + hours) +
        ':' + (minutes < 10 ? '0' : '') + minutes;
    if (!Locale.use12Hour(prefs, tvTimeFormat)) return time;
    return Ui.text(hours < 12 ? '%1 AM' : '%1 PM', time);
}
