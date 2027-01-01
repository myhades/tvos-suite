pragma Singleton
import QtQuick 2.9
import "../data/Messages.js" as Messages
import "../data/Catalog.js" as Catalog

QtObject {
    readonly property url appPlaceholder: Qt.resolvedUrl("../../assets/ui/app-placeholder.png")
    property url customFolder: "file:///media/internal/tvos_suite/"
    property int profileRevision: 0
    readonly property url profileFolder: String(customFolder) + "profiles/"
    property string language: "en"
    readonly property bool chinese: language === "zh-Hans" || language === "zh-Hant"

    function spaced(value) { return Messages.spaced(value); }
    function text(source, first, second) { return spaced(Messages.format(language, source, first, second)); }
    function genres(names, ids) { return Messages.genres(language, names, ids); }
    function languageName(value) {
        var names = Messages.languageNames;
        return Object.prototype.hasOwnProperty.call(names, value) ? names[value] : text("Follow TV language");
    }
    function localizedLanguageName(tag) {
        var names = {"en": "English", "de": "German", "es": "Spanish", "fr": "French", "ja": "Japanese", "zh-Hans": "Simplified Chinese", "zh-Hant": "Traditional Chinese"};
        return text(names[tag] || "Follow TV language");
    }
    function appName(app) {
        return !app ? "" : app.id === Catalog.SETTINGS_ID ? text("Settings") :
               app.id === Catalog.SEARCH_ID ? text("Search") : spaced(app.name);
    }
}
