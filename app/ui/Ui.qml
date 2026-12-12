pragma Singleton
import QtQuick 2.9
import "../data/Messages.js" as Messages
import "../data/Catalog.js" as Catalog

QtObject {
    property string language: "en"
    property string region: ""

    function spaced(value) { return Messages.spaced(value); }
    function text(source, first, second) { return spaced(Messages.format(language, source, first, second, region)); }
    function genres(names, ids) { return Messages.genres(language, names, ids); }
    function languageName(value) {
        var names = {"en": "English", "de": "Deutsch", "zh-Hans": "简体中文", "zh-Hant": "繁體中文"};
        return Object.prototype.hasOwnProperty.call(names, value) ? names[value] : text("Follow TV language");
    }
    function localizedLanguageName(tag) {
        var names = {"en": "English", "de": "German", "zh-Hans": "Simplified Chinese", "zh-Hant": "Traditional Chinese"};
        return text(names[tag] || "Follow TV language");
    }
    function appName(app) {
        return !app ? "" : app.id === Catalog.SETTINGS_ID ? text("Settings") : spaced(app.name);
    }
}
