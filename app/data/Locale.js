.pragma library
.import "Regions.js" as Regions
.import "Messages.js" as Messages
/* Normalize the TV's locale values without changing its system settings. */
function effectiveRegion(prefs, tvRegion) {
    return Regions.code(prefs.tmdbRegion) || Regions.code(tvRegion) || 'US';
}
function language(value) {
    var text = String(value || '').replace(/_/g, '-');
    var chinese = /^zh-(hans|hant)(?:-([a-z]{2}))?(?:-|$)/i.exec(text);
    if (chinese) return 'zh-' + (chinese[2] ? chinese[2].toUpperCase() : chinese[1].toLowerCase() === 'hant' ? 'TW' : 'CN');
    if (!/^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(text)) return 'en-US';
    var parts = text.split('-');
    return parts[0] + (parts[1] ? '-' + parts[1].toUpperCase() : '');
}
function options(prefs, tvRegion, tvLanguage) {
    var market = effectiveRegion(prefs, tvRegion);
    var ui = Messages.resolve(prefs.uiLanguage, tvLanguage);
    var tvTag = language(tvLanguage);
    var lang;
    if (ui === 'zh-Hant') {
        var hk = market === 'HK' || market === 'MO' || (market !== 'TW' && (tvTag === 'zh-HK' || tvTag === 'zh-MO'));
        lang = hk ? 'zh-HK' : 'zh-TW';
    } else if (ui === 'zh-Hans') {
        lang = tvTag === 'zh-SG' ? 'zh-SG' : 'zh-CN';
    } else {
        lang = tvTag.indexOf(ui + '-') === 0 ? tvTag : ({de:'de-DE', es:'es-ES', fr:'fr-FR', ja:'ja-JP'}[ui] || 'en-US');
    }
    return { posterNumber: 10,
             region: market, language: lang };
}
function context(options) { return options.region + '|' + options.language + '|' + (options.posterNumber || 10); }
function use12Hour(prefs, tvTimeFormat) {
    if (prefs.clockMode === '12' || prefs.clockMode === '24') return prefs.clockMode === '12';
    var region = Regions.code(prefs.tmdbRegion);
    return region ? Regions.usesTwelveHour(region) : tvTimeFormat === 'HH12';
}
