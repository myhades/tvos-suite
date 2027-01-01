.pragma library

// Project a TVServices-style document onto the launcher's existing wall and film views.
// Provider order, item identity and actions always belong to the feed.
function filmFeed(feed) {
    return !!feed.matchFilms;
}

function shelfSource(app, override, feed) {
    return override || feed;
}

function usesDiscovery(app, override, feed, projected) {
    var source = shelfSource(app, override, feed);
    return !!app.tmdb && (!source || source.source === 'tmdb' ||
        !!(source.fallback && source.fallback.source === 'tmdb' &&
           (!projected || !projected.items.length || projected.usingFallback)));
}

// Classify the provider that supplied the recommendation. Artwork enrichment
// does not change its provenance. An empty native response is not a shelf.
function sourceLabel(app, override, feed) {
    var source = shelfSource(app, override, feed);
    if (source) {
        if (source.disabled) return 'Unsupported';
        if (source.source === 'tmdb') return app.tmdb ? 'API' : 'Unsupported';
        if (source.source === 'kodi' || source.source === 'custom') return 'API';
        var hasItems = source.kind === 'sectioned' ? (source.sections || []).some(function(s){ return s && s.items && s.items.length; }) :
            source.items && source.items.length;
        if (!hasItems) return 'Unsupported';
        return source.source === 'webos' ? 'System Recommendations' : 'API';
    }
    return usesDiscovery(app, override, feed) ? 'API' : 'Unsupported';
}

function project(feed, limit, artwork, failedCards, appId, language, skipTmdb) {
    var view = { kind: feed.kind, mediaType: feed.mediaType || 'video',
                 style: feed.kind === 'carousel' ? 'carousel' : 'row', items: [], candidates: [] };
    var sections = feed.kind === 'sectioned' ? feed.sections : [{items: feed.items}];
    if (!Array.isArray(sections)) return view;
    var matching = !skipTmdb && filmFeed(feed), groups = 0;
    var cap = feed.kind === 'sectioned' ? 8 : feed.kind === 'inset' ? 4 : limit;
    sections.forEach(function (section) {
        if (groups >= 4 || !section || !Array.isArray(section.items)) return;
        var seen = {}, size = 0;
        section.items.forEach(function (raw) {
            if (size >= cap || !raw || !raw.id) return;
            var key = matchKey(raw, appId), item, identity = raw.id;
            if (matching) {
                view.candidates.push({key:key, item:raw});
                var art = (feed.matchLanguage && feed.matchLanguage === language && raw.tmdbMatch) || (artwork && artwork[key]);
                if (!art || !art.tmdbId || !art.backdrop) return;
                identity = art.mediaType + ':' + art.tmdbId + ':' + (raw.season || '');
                item = Object.assign({}, art, {id:raw.id, displayAction:raw.displayAction, playAction:raw.playAction});
            } else {
                if (!(raw.card || raw.backdrop)) return;
                item = Object.assign({}, raw);
                if (feed.kind === 'sectioned' && item.largeCard && !(failedCards && failedCards[item.largeCard])) {
                    item.fallbackCard = item.card;
                    item.card = item.largeCard;
                }
            }
            if (seen['$' + identity]) return;
            seen['$' + identity] = true;
            item.artworkKey = key;
            item.card = item.card || item.backdrop;
            item.backdrop = item.backdrop || item.card;
            item.groupId = section.id || raw.groupId || '';
            item.sectionTitle = section.title || '';
            item.sectionTitleKey = section.titleKey || '';
            item.shape = feed.kind === 'inset' ? 'inset' : raw.shape || item.shape || 'hdtv';
            item.actionsOnly = feed.kind === 'carousel' && feed.style === 'actions';
            ['displayAction','playAction'].forEach(function (k) {
                if (!item[k] || typeof item[k] !== 'object' || Array.isArray(item[k])) delete item[k];
            });
            if (feed.kind === 'carousel' && !raw.explicitActions && !item.playAction && item.displayAction) item.playAction = item.displayAction;
            view.items.push(item);
            size++;
        });
        if (size) groups++;
    });
    return view;
}

// Discovery is the only feed assembled in QML. Apply its rules before taking the visible page.
function discoveryView(app, items, view, limit) {
    if (!app.tmdb || !app.style || !Array.isArray(items)) return;
    var kind = view.layout || (app.style === 'row' ? 'sectioned' : 'carousel');
    var count = Math.min(view.limit || limit, kind === 'inset' ? 4 : kind === 'sectioned' ? 8 : limit);
    var filter = view.filter, sort = view.sort;
    if (filter) {
        items = items.filter(function(item) {
            var year = Number(item.year);
            if ((filter.min_year || filter.max_year) &&
                    (!year || year < (filter.min_year || 1) || year > (filter.max_year || 9999))) return false;
            return (filter.require || []).every(function(key) {
                return !!item[{title:'name',poster:'card',backdrop:'backdrop',play:'playAction',details:'displayAction'}[key]];
            });
        });
    }
    if (sort) {
        var key = function(row) {
            if (sort.by === 'title') return (row.name || '').trim().toLowerCase();
            return String((sort.by === 'release_date' && row.releaseDate) || row.year || '');
        };
        items = items.slice().sort(function(a,b) {
            var x = key(a), y = key(b);
            if (!x || !y) return Number(!!y) - Number(!!x);
            return (x < y ? -1 : x > y ? 1 : 0) * (sort.order === 'desc' ? -1 : 1);
        });
    }
    items = items.slice(0, count);
    if (view.shape || kind === 'inset' || view.style === 'actions') {
        items = items.map(function(item) {
            return Object.assign({}, item, {shape:kind === 'inset' ? 'inset' : view.shape || item.shape,
                                            actionsOnly:view.style === 'actions'});
        });
    }
    return {kind:kind, style:kind === 'carousel' ? 'carousel' : 'row', items:items};
}

function collect(overrides, feeds, discovery, apps, limit, artwork, failedCards, language, skipTmdb) {
    var result = {};
    apps.forEach(function (app) {
        var source = shelfSource(app, overrides[app.id], feeds[app.id]);
        if (source && source.disabled) return;
        function resolve(feed) {
            if (!feed || feed.source === 'tmdb')
                return !skipTmdb && discoveryView(app, discovery[app.id], feed && feed.presentation || {}, limit);
            if (['carousel','sectioned','inset'].indexOf(feed.kind) >= 0)
                return project(feed, limit, artwork, failedCards, app.id, language, skipTmdb);
        }
        var view = resolve(source);
        if ((!view || !view.items.length) && source && source.fallback) {
            var backup = resolve(source.fallback);
            if (backup) {
                // Keep matching the primary while a usable backup is on screen.
                if (view && view.candidates && view.candidates.length) backup.candidates = view.candidates;
                backup.usingFallback = true;
                view = backup;
            }
        }
        if (view) result[app.id] = view;
    });
    return result;
}

function matchKey(item, appId) {
    return JSON.stringify([appId || '', item.netflixId || item.providerId || '', item.name,
                           item.seriesTitle || '', item.year || '', item.season || '', item.workType || '', item.imdbId || '']);
}

function focusButtons(item) {
    // Discovery items open the owning app.
    if (!item || !item.artworkKey) return ['play','display'];
    var buttons = [];
    if (item.playAction) buttons.push('play');
    if (item.displayAction) buttons.push('display');
    return buttons;
}

function cardWidth(shape) {
    if (shape === 'square') return 472;
    if (shape === 'poster') return 300;
    if (shape === 'inset') return 1740;
    return 840;
}

function wallLayout(items, gap) {
    var offsets = [0];
    items.forEach(function (it) { offsets.push(offsets[offsets.length - 1] + cardWidth(it.shape) + (it.shape === 'poster' ? 60 : gap)); });
    return offsets;
}

function wallGroups(items) {
    var groups = [];
    items.forEach(function (item, index) {
        var last = groups[groups.length - 1];
        if (last && last.item.groupId === item.groupId && last.item.sectionTitle === item.sectionTitle &&
                last.item.sectionTitleKey === item.sectionTitleKey) {
            last.end = index;
        } else {
            groups.push({start: index, end: index, item: item});
        }
    });
    return groups;
}

// Keep the viewport still until focus would leave it. The last card's trailing edge is
// the scroll limit, even when the viewport holds a fractional number of cards.
function wallScroll(previous, focus, offsets, items, viewport) {
    if (!items.length || focus < 0 || viewport <= 0) return 0;
    var last = items.length - 1;
    focus = Math.min(focus, last);
    var maxScroll = Math.max(0, offsets[last] + cardWidth(items[last].shape) - viewport);
    if (focus === 0) return 0;
    if (focus === last) return maxScroll;
    var right = offsets[focus] + cardWidth(items[focus].shape);
    // Interior portrait slots settle 10 px outside the resting margins on the side of travel.
    var overhang = items[focus].shape === 'poster' ? 10 : 0;
    return Math.max(0, Math.min(maxScroll, offsets[focus] + overhang, Math.max(previous, right - viewport - overhang)));
}

function firstFullCard(offset, offsets, items) {
    var i = 0;
    while (i < offsets.length - 2 && offsets[i] + (items[i].shape === 'poster' ? 10 : 0) < offset - 0.5) ++i;
    return i;
}

// The heading sticks to the viewport's leading margin while its whole label still
// fits above the group. Its trailing edge then travels with the group's last poster.
function headingOrigin(scroll, start, end, labelWidth) {
    return Math.max(start, Math.min(scroll, end - labelWidth));
}
