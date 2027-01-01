.pragma library
.import "../locales/LocaleData.js" as Data

// Keep the required TMDB attribution in its original wording in every language.
var tmdb = "This product uses the TMDB API but is not endorsed or certified by TMDB."
function content(language) {
    return Data.get(language).legal.concat([tmdb]).join("\n\n");
}
function analytics(language) {
    return Data.get(language).analytics.join("\n\n");
}
