.pragma library
.import "../locales/LocaleData.js" as Data

var languages = Data.tags.slice(1);
// Legacy shelves may only have a translated genre name. Prefer provider IDs.
var aliases;
function genres(language, names, ids) {
    var parts = names ? String(names).split(/\s*\/\s*/) : [];
    var count = Math.max(parts.length, ids ? ids.length : 0);
    var result = [], labels = Data.get(language).genres;
    for (var i = 0; i < count; i++) {
        var name = (parts[i] || '').trim();
        var id = ids && ids[i];
        if (name && !Object.prototype.hasOwnProperty.call(labels,id)) {
            if (!aliases) aliases = Data.read("genres") || {};
            id = aliases[name.toLowerCase()];
        }
        if (Object.prototype.hasOwnProperty.call(labels,id)) result.push(labels[id]);
        else if (name) result.push(name);
    }
    return result.join(' / ');
}

var languageNames = {"en":"English", "zh-Hans":"简体中文", "zh-Hant":"繁體中文", "ja":"日本語",
                     "es":"Español", "fr":"Français", "de":"Deutsch"};

function greetingOrder(preferred) {
    var first = languageNames[preferred] ? preferred : "en";
    return [first].concat(Object.keys(languageNames).filter(function (tag) { return tag !== first; }));
}

function languageChoices(current) {
    return ['auto', current].concat(['de', 'en', 'es', 'zh-Hant', 'fr', 'zh-Hans', 'ja'].filter(function (tag) { return tag !== current; }));
}

function resolve(preference, tvLanguage) {
    var tag = String(preference && preference !== 'auto' ? preference : tvLanguage || '').replace(/_/g, '-').toLowerCase();
    if (/^(de|es|fr|ja)(?:-|$)/.test(tag)) return tag.slice(0,2);
    if (/^zh(?:-|$)/.test(tag)) {
        if (/(?:^|-)hans(?:-|$)/.test(tag)) return 'zh-Hans';
        return /(?:^|-)(hant|tw|hk|mo)(?:-|$)/.test(tag) ? 'zh-Hant' : 'zh-Hans';
    }
    return 'en';
}

// Only format display strings. Leave existing whitespace, punctuation, editable values and IDs intact.
function spaced(value) {
    var text = String(value == null ? '' : value);
    return text.replace(afterHan, '$1\u2009$2').replace(beforeHan, '$1\u2009$2');
}
var afterHan = /([\u3400-\u9fff\uf900-\ufaff]|[\ud840-\ud888][\udc00-\udfff])([A-Za-z0-9\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u02af])/g
var beforeHan = /([A-Za-z0-9\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u02af])([\u3400-\u9fff\uf900-\ufaff]|[\ud840-\ud888][\udc00-\udfff])/g

// Keep existing source-string callers while new screens can use stable message IDs.
var keys;
function format(language, source, first, second) {
    if (source === "%1 Minutes" && Number(first) === 1) source = "1 Minute";
    var text = source;
    if (language !== "en") text = translated(language, source);
    return text.replace(/%([12])/g, function (match, n) {
        var value = n === '1' ? first : second;
        return value === undefined ? match : String(value);
    });
}
function translated(language, source) {
    if (!keys) {
        var base = Data.get("en").messages;
        keys = Object.create(null);
        Object.keys(base).forEach(function(id) { keys[base[id]] = id; });
    }
    var id = keys[source];
    return id ? Data.get(language).messages[id] || source : source;
}
