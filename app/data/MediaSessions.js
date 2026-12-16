// Only combine reports for the same pipeline. Unknown time is distinct from 0 ms.
function number(value) {
    if (typeof value !== 'number' && !(typeof value === 'string' && value.trim())) return -1;
    var n = Number(value);
    return isFinite(n) && n >= 0 ? n : -1;
}

function text(value) {
    return typeof value === 'string' ? value.trim() : '';
}

function enrich(session, data) {
    if (!data || typeof data !== 'object') return session;
    var source = data.sourceInfo || {};
    var fields = [data.metadata, source.metadata, data, source];
    fields.forEach(function(info) {
        if (!info) return;
        session.title = session.title || text(info.title);
        session.artist = session.artist || text(info.artist) || text(info.albumArtist);
        var art = info.artwork || info.albumArtUri;
        if (Array.isArray(art)) art = art[0];
        session.art = session.art || text(art && (art.src || art.url || art));
        if (!session.duration && number(info.duration)>0) session.duration = Number(info.duration);
        if (session.position < 0 && number(info.currentTime)>=0) session.position = Number(info.currentTime);
    });
    var action = session.playing ? 'pause' : 'play';
    var flag = session.playing ? 'canPause' : 'canPlay';
    var actions = data.supportedActions;
    if (data[flag] === false || source[flag] === false || data.controllable===false ||
            (Array.isArray(actions) && actions.indexOf(action)<0 && actions.indexOf('playPause')<0))
        session.canToggle = false;
    return session;
}

function withTiming(session, response) {
    if (!response || !response.returnValue || !response.data) return session;
    var state;
    try {
        state = typeof response.data==='string' ? JSON.parse(response.data) : response.data;
    } catch (e) { return session; }
    if (!state || (state.mediaId && state.mediaId!==session.id)) return session;
    if (number(state.currentTime)>=0) {
        session.position = Number(state.currentTime);
        session.sampledAt = Date.now();
    }
    return enrich(session,state);
}

function rows(reply) {
    if (!reply || reply.returnValue===false) return [];
    var list = Array.isArray(reply) ? reply : reply && (reply.foregroundAppInfo || reply.pipelines);
    return Array.isArray(list) ? list : [];
}

function supplement(session, response) {
    if (!session.id) return session;
    var pipe = rows(response).find(function(p) {
        return p && (p.mediaId || p.id)===session.id && (!p.appId || p.appId===session.app);
    });
    return enrich(session,pipe);
}

// A preloaded decoder is not evidence of playback.
function current(reply, previous, catalog, ownId) {
    var best, bestPlaying, score = -1;
    rows(reply).forEach(function(p) {
        if (!p || !p.appId || p.appId===ownId || p.type==='camera') return;
        var state = String(p.playState || p.mediaState || '').toLowerCase().replace(/^media_/, '');
        var playing = state==='play' || state==='playing';
        if (!playing && state!=='pause' && state!=='paused') return;
        var id = p.mediaId || p.id || '';
        var rank = (playing ? 4 : 0)+(p.is_foreground ? 2 : 0)+(id && id===previous ? 1 : 0);
        if (rank<score || (rank===score && !(Number(p.timestamp)>Number(best.timestamp || 0)))) return;
        best = p;
        bestPlaying = playing;
        score = rank;
    });
    if (!best) return {};
    var app = catalog && catalog[best.appId] || {};
    var id = best.mediaId || best.id || '';
    return enrich({active:true, audioOnly:/spotify|applemusic|podcast/i.test(best.appId) || best.type==='audio',
        playing:bestPlaying, id:id, app:best.appId, name:app.name || '', appIcon:app.tile || app.icon || '',
        title:'', artist:'', art:'', duration:0, position:-1, sampledAt:Date.now(), canToggle:!!id},best);
}
