.pragma library

// Public title metadata. Only the catalog ID goes to Netflix.
function pageUrl(id, language) {
    if (!/^[0-9]{5,12}$/.test(String(id))) return '';
    var region = /^zh-(HK|TW|MO)$/i.test(language) ? 'tw' : /^zh/i.test(language) ? 'sg-zh' :
                 /^de/i.test(language) ? 'de' : 'hk-en';
    return 'https://www.netflix.com/' + region + '/title/' + id;
}

function unescapeText(text) {
    return text.replace(/&(#x[0-9a-f]+|#\d+|amp|quot|apos|lt|gt);/gi, function (s, entity) {
        if (entity[0] === '#') {
            var hex = entity[1].toLowerCase() === 'x';
            var value = parseInt(entity.slice(hex ? 2 : 1), hex ? 16 : 10);
            return value <= 0x10ffff ? String.fromCodePoint(value) : s;
        }
        return {amp:'&', quot:'"', apos:"'", lt:'<', gt:'>'}[entity.toLowerCase()];
    });
}

function metadata(html, id, language) {
    var tags = html.match(/<meta\b[^>]*>/gi) || [], values = {};
    tags.forEach(function (tag) {
        var property = /\sproperty=["']og:(url|image|description|locale)["']/i.exec(tag);
        if (!property) return;
        var content = /\scontent=(["'])([\s\S]*?)\1/i.exec(tag);
        if (content) values[property[1]] = unescapeText(content[2]);
    });
    var canonical = /^https:\/\/www\.netflix\.com\/(?:[a-z-]+\/)?title\/(\d+)\/?$/i.exec(values.url || '');
    if (!canonical || canonical[1] !== String(id) || !values.image || !values.description || !values.locale) return null;
    var lang = String(values.locale || '').toLowerCase().replace('_','-');
    var wanted = language.toLowerCase();
    var sameLanguage = lang.split('-')[0] === wanted.split('-')[0];
    if (sameLanguage && /^zh/.test(wanted))
        sameLanguage = /^zh-(hk|mo|tw|hant)/.test(wanted) === /^zh-(hk|mo|tw|hant)/.test(lang);
    return { overview: sameLanguage ? values.description : '',
             backdrop: /^https:\/\/[a-z0-9.-]+\.(?:nflxso|nflximg)\.net\//i.test(values.image) ? values.image : '' };
}

function needsSummary(art, language) {
    var overview = art && art.overview || '';
    return !(art && art.backdrop) || overview.length < (/^zh/i.test(language) ? 100 : 220);
}

function merge(art, info) {
    if (!info) return art;
    var result = art || {};
    if (!result.backdrop && info.backdrop) result.backdrop = info.backdrop;
    if (info.overview && info.overview.length > (result.overview || '').length) result.overview = info.overview;
    return result;
}

function supplement(id, language, art, done) {
    var url = pageUrl(id, language);
    if (!url || !needsSummary(art, language)) { done(art); return; }
    var xhr = new XMLHttpRequest(), finished = false;
    xhr.onreadystatechange = function () {
        if (finished || xhr.readyState < XMLHttpRequest.LOADING) return;
        var chunk = (xhr.responseText || '').slice(0, 65536);
        var info = xhr.status >= 200 && xhr.status < 300 ? metadata(chunk, id, language) : null;
        if (!info && xhr.readyState !== XMLHttpRequest.DONE && chunk.length < 65536) return;
        finished = true;
        if (xhr.readyState !== XMLHttpRequest.DONE) xhr.abort();
        done(merge(art, info));
    };
    xhr.open('GET', url);
    xhr.setRequestHeader('Range', 'bytes=0-65535');
    xhr.send();
}
