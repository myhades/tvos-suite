.pragma library

// Project a TVServices-style document onto the launcher's existing wall and film views.
// Provider order, item identity and actions always belong to the feed.
function filmProvider(appId) {
    return ['netflix','amazon','com.disney.disneyplus-prod','com.apple.appletv'].indexOf(appId) >= 0;
}

function filmFeed(feed, appId) {
    return feed.source === 'webos' && (feed.matchFilms || filmProvider(appId));
}

// Apple TV can publish an empty launch point even after sign-in.
function shelfSource(app, override, feed) {
    if (override) return override;
    if (app.id === 'com.apple.appletv' && feed && feed.source === 'webos' &&
            (!feed.items || !feed.items.length)) return null;
    return feed;
}

function usesDiscovery(app, override, feed) {
    return !!app.tmdb && (!filmProvider(app.id) || app.id === 'com.apple.appletv') &&
           !shelfSource(app, override, feed);
}

// Classify the provider that supplied the recommendation. Artwork enrichment
// does not change its provenance. An empty native response is not a shelf.
function sourceLabel(app, override, feed) {
    var source = shelfSource(app, override, feed);
    if (source) {
        if (source.source === 'kodi' || source.source === 'custom') return 'API';
        var hasItems = source.kind === 'sectioned' ? (source.sections || []).some(function(s){ return s && s.items && s.items.length; }) :
            source.items && source.items.length;
        if (!hasItems) return 'Unsupported';
        return source.source === 'webos' ? 'System Recommendations' : 'API';
    }
    return usesDiscovery(app, override, feed) ? 'API' : 'Unsupported';
}

function project(feed, limit, artwork, failedCards, appId, language) {
    var view = { kind: feed.kind, mediaType: feed.mediaType || 'video',
                 style: feed.kind === 'carousel' ? 'carousel' : 'row', items: [], candidates: [] };
    var sections = feed.kind === 'sectioned' ? feed.sections : [{items: feed.items}];
    if (!Array.isArray(sections)) return view;
    var matching = filmFeed(feed, appId), groups = 0;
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
            item.shape = feed.kind === 'inset' ? 'inset' : item.shape || 'hdtv';
            item.actionsOnly = feed.kind === 'carousel' && feed.style === 'actions';
            ['displayAction','playAction'].forEach(function (k) {
                if (!item[k] || typeof item[k] !== 'object' || Array.isArray(item[k])) delete item[k];
            });
            if (feed.kind === 'carousel' && !item.playAction && item.displayAction) item.playAction = item.displayAction;
            view.items.push(item);
            size++;
        });
        if (size) groups++;
    });
    return view;
}

function collect(overrides, feeds, discovery, apps, limit, artwork, failedCards, language) {
    var result = {};
    apps.forEach(function (app) {
        var source = shelfSource(app, overrides[app.id], feeds[app.id]);
        if (source) {
            if (['carousel','sectioned','inset'].indexOf(source.kind) >= 0)
                result[app.id] = project(source, limit, artwork, failedCards, app.id, language);
        } else {
            var items = usesDiscovery(app) && discovery[app.id];
            if (Array.isArray(items) && app.style)
                result[app.id] = {kind: app.style === 'row' ? 'sectioned' : 'carousel', style: app.style, items: items.slice(0, app.style === 'row' ? 8 : limit)};
        }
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
