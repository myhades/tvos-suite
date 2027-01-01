.pragma library
.import "../locales/LocaleData.js" as Data

function content(language) {
    var copy = Data.get(language);
    // Keep TMDB’s specified notice alongside its translation.
    var original = Data.get("en").tmdbAttribution;
    var notice = copy.tmdbAttribution;
    if (notice && notice !== original) notice += "\n" + original;
    return copy.legal.concat([notice || original]).join("\n\n");
}
function analytics(language) {
    return Data.get(language).analytics.join("\n\n");
}
