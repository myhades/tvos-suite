.pragma library
/* TMDB: popular shows on each Dock streaming app (up to the selected poster count). Backdrops are 1920x1080 on screen: TMDB has no such
   size (w1280 is the largest below "original"), so the original is fetched and decoded straight to 1920x1080
   (SceneLayer's sourceSize); row cards use w1280; title logos the original PNG, decoded at display size. The only network requests are to
   api.themoviedb.org and image.tmdb.org. */

var API = 'https://api.themoviedb.org/3', IMG = 'https://image.tmdb.org/t/p/';
var TTL = 12 * 3600 * 1000;

/* Some title logos are SVG (Silo's), which Qt here can't draw, so the show's name was shown instead. TMDB serves
   the same logo as a PNG at the same path with a .png extension (the original, decoded at display size). */
function pngLogo(url) { return /\.svg$/i.test(url) ? url.slice(0, -4) + '.png' : url; }

function getJSON(url, done) {
    var xhr = new XMLHttpRequest();
    xhr.onreadystatechange = function () {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        var data = null;
        try { if (xhr.status === 200) data = JSON.parse(xhr.responseText); } catch (e) {}
        done(data);
    };
    xhr.open('GET', url);
    xhr.send();
}

function comparableTitle(title) {
    var s = String(title || '').toLowerCase();
    if (s.normalize) s = s.normalize('NFKC');
    return s.replace(/[\s:：∶\-–—·.,，。!！?？、'’"“”《》()（）]/g, '');
}

function lookupName(item) {
    if (item.seriesTitle) return item.seriesTitle;
    if (item.season) return item.name.replace(/\s*[-–—:：]?\s*(?:第\s*[0-9一二三四五六七八九十]+\s*季|season\s+\d+|staffel\s+\d+)\s*$/i,'').trim() || item.name;
    return item.name;
}

function eligibleWorks(item, response) {
    return (response.results || []).filter(function (v) {
        if (v.media_type !== 'movie' && v.media_type !== 'tv') return false;
        if (item.workType && item.workType !== v.media_type) return false;
        var year = String(v.release_date || v.first_air_date || '').slice(0,4);
        if (item.season) return v.media_type === 'tv' && (!item.year || !year || Number(year) <= Number(item.year));
        return !item.year || year === String(item.year);
    });
}

function titleMatches(name, detail) {
    var title = comparableTitle(name);
    return !!title && [detail.title, detail.name, detail.original_title, detail.original_name].some(function (s) {
        return comparableTitle(s) === title;
    });
}

function matchesAlias(name, detail) {
    var title = comparableTitle(name), aliases = detail.alternative_titles || {};
    return !!title && ((aliases.titles || aliases.results || []).some(function (a) {
        return comparableTitle(a.title) === title;
    }) || ((detail.translations || {}).translations || []).some(function (row) {
        return titleMatches(name, row.data || {});
    }));
}

function localizedOverview(detail, language) {
    var parts = language.split('-'), best = detail.overview || '';
    var rows = (detail.translations || {}).translations || [];
    rows.forEach(function (row) {
        if (row.iso_639_1 !== parts[0]) return;
        if (parts[0] === 'zh') {
            var regions = /^(HK|MO|TW)$/.test(parts[1]) ? ['HK','TW','MO'] : ['CN','SG','MY'];
            if (regions.indexOf(row.iso_3166_1) < 0) return;
        }
        var text = (row.data || {}).overview || '';
        if (text.length > best.length) best = text;
    });
    return best;
}

// Backdrops and title marks are composited separately. TMDB's unqualified
// backdrop_path may be in any language when no textless backdrop is available.
function setArtwork(art, detail, lang) {
    var images = detail.images || {};
    function image(rows, tag) {
        return (rows || []).filter(function (v) { return v.iso_639_1 === tag && v.file_path; })[0];
    }
    var backdrop = image(images.backdrops, null) || image(images.backdrops, lang);
    var path = backdrop ? backdrop.file_path : (!Array.isArray(images.backdrops) && detail.backdrop_path);
    art.backdrop = path ? IMG + 'original' + path : '';
    art.card = path ? IMG + 'w1280' + path : '';
    var logo = image(images.logos, lang);
    art.logo = logo ? pngLogo(IMG + 'original' + logo.file_path) : '';
}

// null = transient failure; {} = successful lookup with no safe match or artwork.
function artworkFor(key, item, language, done, read) {
    read = read || getJSON;
    var query = 'api_key=' + encodeURIComponent(key) + '&language=' + encodeURIComponent(language);
    var name = lookupName(item), lang = language.split('-')[0];
    function resolve(candidates, byId) {
        // Never choose the most popular homonym. Check translated and alternate titles on shortlists.
        if (candidates.length > 6) {
            candidates = candidates.filter(function (c) { return titleMatches(name, c); });
            if (!item.year || candidates.length !== 1) { done({}); return; }
        }
        var hits = [];
        function inspect(index) {
            if (hits.length > 1 || index === candidates.length) {
                done(hits.length === 1 && hits[0].backdrop ? hits[0] : {});
                return;
            }
            var work = candidates[index];
            read(API + '/' + work.media_type + '/' + work.id + '?' + query +
                '&append_to_response=images,translations,alternative_titles&include_image_language=' +
                encodeURIComponent(lang + ',null'), function (v) {
                if (!v || v.id !== work.id) { done(null); return; }
                var season = item.season && (v.seasons || []).filter(function (s) {
                    return Number(s.season_number) === Number(item.season);
                })[0];
                var year = String(v.release_date || v.first_air_date || '').slice(0,4);
                var seasonYear = season && String(season.air_date || '').slice(0,4);
                if ((!item.season || (season && (!item.year || String(item.year) === seasonYear ||
                        String(item.year) === year))) &&
                        (byId || titleMatches(name, v) || matchesAlias(name, v))) {
                    var art = {tmdbId:v.id, mediaType:work.media_type, name:v.title || v.name,
                        overview:localizedOverview(v, language), year:seasonYear || year,
                        genreIds:(v.genres || []).map(function(g) { return g.id; }),
                        genre:(v.genres || []).map(function(g) { return g.name; }).join(' / '),
                        runtime:v.runtime || 0, episodeMinutes:(v.episode_run_time || [])[0] || 0};
                    if (lang === 'zh' && !/[\u3400-\u9fff]/.test(art.name || '') && /[\u3400-\u9fff]/.test(name))
                        art.name = name;
                    if (season) art.name += ' · ' + (season.name || 'S' + item.season);
                    setArtwork(art, v, lang);
                    hits.push(art);
                }
                inspect(index + 1);
            });
        }
        inspect(0);
    }

    if (/^tt[0-9]+$/.test(item.imdbId || '')) {
        read(API + '/find/' + item.imdbId + '?' + query + '&external_source=imdb_id', function (r) {
            if (!r) { done(null); return; }
            var found = [];
            [['movie', r.movie_results], ['tv', r.tv_results]].forEach(function (bucket) {
                (bucket[1] || []).forEach(function (work) {
                    found.push(Object.assign({}, work, {media_type:bucket[0]}));
                });
            });
            resolve(eligibleWorks(item, {results:found}), true);
        });
        return;
    }
    var type = item.workType || (item.season ? 'tv' : 'multi');
    var url = API + '/search/' + type + '?' + query + '&query=' + encodeURIComponent(name);
    if (type === 'movie' && item.year) url += '&primary_release_year=' + item.year;
    var results = [];
    function page(n) {
        read(url + '&page=' + n, function (r) {
            if (!r || !Array.isArray(r.results)) { done(null); return; }
            if (r.total_pages > 3) { done({}); return; }
            r.results.forEach(function (v) { if (type !== 'multi') v.media_type = type; results.push(v); });
            if (n < r.total_pages) page(n + 1);
            else resolve(eligibleWorks(item, {results:results}), false);
        });
    }
    page(1);
}

// apps: [{ id, tmdb, style }]. done(items) with items: appId -> [{ name, overview, backdrop, card, logo }], or null.
function refresh(key, apps, done, options, active) {
    options = options || { region: 'US', language: 'en-US' };
    var region = encodeURIComponent(options.region), language = encodeURIComponent(options.language);
    var logoLanguage = options.language.split('-')[0];
    var since = new Date(Date.now() - 4 * 365 * 24 * 3600 * 1000).toISOString().slice(0, 10);
    var pending = 0, fresh = {}, any = false, unavailable = [];
    apps.forEach(function (app) {
        if (!app.tmdb) return;
        pending++;
        getJSON(API + '/discover/tv?api_key=' + key + '&watch_region=' + region + '&language=' + language + '&with_watch_providers=' + encodeURIComponent(String(app.tmdb)) +
            '&sort_by=popularity.desc&first_air_date.gte=' + since + '&vote_count.gte=40&include_adult=false',
            function (data) {
                if (active && !active()) return;
                if (!data || !Array.isArray(data.results)) unavailable.push(app.id);
                var shows = ((data && Array.isArray(data.results)) ? data.results : []).filter(function (s) { return s.backdrop_path; }).slice(0, options.posterNumber || 10);
                var items = shows.map(function (s) {
                    return { name: s.name, overview: s.overview || '', year: (s.first_air_date || '').slice(0, 4), releaseDate: s.first_air_date || '',
                             backdrop: IMG + 'original' + s.backdrop_path,
                             card: IMG + 'w1280' + s.backdrop_path, logo: '' };
                });
                var logosLeft = app.style === 'carousel' ? shows.length : 0;
                if (!logosLeft) return finish();
                shows.forEach(function (s, i) {
                    getJSON(API + '/tv/' + s.id + '?api_key=' + key + '&language=' + language +
                        '&append_to_response=images&include_image_language=' + encodeURIComponent(logoLanguage + ',null'), function (detail) {
                        if (detail) {
                            var genres = (detail.genres || []).slice(0, 2);
                            items[i].genre = genres.map(function (g) { return g.name; }).join(' / ');
                            items[i].genreIds = genres.map(function (g) { return g.id; });
                            items[i].episodeMinutes = (detail.episode_run_time || [])[0] || 0;
                        }
                        if (detail) setArtwork(items[i], detail, logoLanguage);
                        if (--logosLeft === 0) finish();
                    });
                });
                function finish() {
                    items = items.filter(function (v) { return !!v.backdrop; });
                    if (items.length) { fresh[app.id] = items; any = true; }
                    if (--pending === 0) done(any ? fresh : null, unavailable);
                }
            });
    });
    if (!pending) done(null);
}
