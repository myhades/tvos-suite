.pragma library
.import "../locales/LocaleData.js" as Data

function labels(language) { return Data.get(language).labels; }
function pages(language) { return Data.get(language).setup; }
function localized(language, spaced) {
    var source = pages(language);
    if (language !== 'zh-Hans' && language !== 'zh-Hant') return source;
    function format(s) {
        return spaced(s.replace(/([\u3400-\u9fff]) ([a-zA-Z0-9])/g, '$1$2')
                       .replace(/([a-zA-Z0-9]) ([\u3400-\u9fff])/g, '$1$2'));
    }
    var result = {};
    Object.keys(source).forEach(function (key) {
        var value = source[key];
        result[key] = Array.isArray(value) ? value.map(format) : format(value);
    });
    return result;
}

var symbols = {setup:"sparkles.tv", profileName:"house.fill", backup:"externaldrive.badge.timemachine", home:"home-screen",
               privacy:"privacy.handshake", analytics:"analytics", pair:"house.fill", catalog:"house.fill", code:"lock.fill",
               paired:"checkmark.circle.fill", updates:"gearshape.arrow.triangle.2.circlepath"}

var panels = ["setup","profileName","backup","home","privacy","analytics","family","pair","code","catalog","paired","updates","remote"];
