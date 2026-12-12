function withTiming(session, response) {
    if (!response || !response.returnValue || !response.data) return session;
    try {
        var state=typeof response.data==='string' ? JSON.parse(response.data) : response.data;
        session.duration=Math.max(0,Number(state.sourceInfo && state.sourceInfo.duration) || 0);
        session.sampledAt=Date.now();
        session.position=Math.min(session.duration,Math.max(0,Number(state.currentTime) || 0));
    } catch (e) {}
    return session;
}

// Retail availability varies. A preloaded decoder is not evidence of playback.
function current(reply, previous, catalog, ownId) {
    var list=Array.isArray(reply) ? reply : reply && reply.pipelines;
    if (!Array.isArray(list)) return {};
    var candidates=list.filter(function(p){
        return p && p.appId && p.appId!==ownId && (p.mediaId || p.id) && p.type!=='camera' &&
            /^(?:media_)?(?:play|pause)$/i.test(p.mediaState || '');
    }).sort(function(a,b){
        function rank(p) {return (/play$/i.test(p.mediaState)?4:0)+(p.is_foreground?2:0)+(p.mediaId===previous?1:0);}
        return rank(b)-rank(a) || Number(b.timestamp || 0)-Number(a.timestamp || 0);
    });
    if (!candidates.length) return {};
    var p=candidates[0], app=catalog && catalog[p.appId] || {}, meta=p.metadata || {};
    return {active:true,audioOnly:/spotify|applemusic|podcast/i.test(p.appId) || p.type==='audio',playing:/play$/i.test(p.mediaState),id:p.mediaId || p.id,app:p.appId,
            name:app.name || '',title:meta.title || '',artist:meta.artist || '',art:meta.artwork || '',appIcon:app.tile || app.icon || ''};
}
