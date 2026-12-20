import QtQuick 2.9
import "../data/MediaSessions.js" as MediaSessions

Item {
    id: sessionModel
    property var host
    property bool centerOpen
    property bool voicedSaver
    function call(uri, data, done) { host.call(uri, data, done); }
    property var media: ({})
    property bool previewMedia: false
    property int mediaEpoch: 0
    property string rejectedTransport: ""
    property string pendingTransport: ""
    property int transportSerial: 0
    function transportKey(session) {
        return session.id ? JSON.stringify([session.app,session.id,session.playing]) : "";
    }
    function publishSession(session) {
        var key=transportKey(session);
        if (key!==rejectedTransport) rejectedTransport="";
        if (key!==pendingTransport) { pendingTransport=""; transportTimeout.stop(); }
        if (!key || rejectedTransport===key) session.canToggle=false;
        media=session;
    }
    function refreshMedia() {
        if (!host.luna || previewMedia) return;
        var epoch=++mediaEpoch;
        function stale() { return epoch!==mediaEpoch || previewMedia; }
        call('luna://com.webos.media/getForegroundAppInfo',{},function(reply){
            if (stale()) return;
            var foreground=MediaSessions.current(reply,media.id,host.appById,host.appId);
            if (foreground.active && !centerOpen) { publishSession(foreground); return; }
            // Publish a new source immediately. Never show the previous app's art while waiting.
            if (foreground.active && (foreground.app!==media.app || foreground.id!==media.id))
                publishSession(Object.assign({},foreground));
            call('luna://com.webos.media/getActivePipelines',{},function(pipes){
                if (stale()) return;
                var session=foreground.active ? MediaSessions.supplement(foreground,pipes)
                    : MediaSessions.current(pipes,media.id,host.appById,host.appId);
                if (!centerOpen || !session.id) { publishSession(session); return; }
                call('luna://com.webos.media/getPipelineState',{mediaId:session.id},function(result){
                    if (!stale()) publishSession(MediaSessions.withTiming(session,result));
                });
            });
        });
    }
    function toggleMediaPlayback() {
        if (!mediaActive || !media.canToggle || !media.id || pendingTransport) return;
        if (previewMedia) {
            var changed=Object.assign({},media);
            if (changed.playing && changed.sampledAt && changed.position>=0 && changed.duration>0)
                changed.position=Math.min(changed.duration,changed.position+Date.now()-changed.sampledAt);
            changed.sampledAt=Date.now(); changed.playing=!changed.playing; media=changed; return;
        }
        var key=transportKey(media), serial=++transportSerial;
        pendingTransport=key;
        transportTimeout.restart();
        call('luna://com.webos.media/'+(media.playing?'pause':'play'),{mediaId:media.id},function(r){
            if (serial!==transportSerial || pendingTransport!==key || key!==transportKey(media)) return;
            if (r && r.returnValue) refreshMedia();
            else rejectTransport();
        });
    }
    function rejectTransport() {
        if (!pendingTransport || pendingTransport!==transportKey(media)) return;
        transportTimeout.stop();
        rejectedTransport=pendingTransport;
        pendingTransport="";
        media=Object.assign({},media,{canToggle:false});
    }
    // A successful service reply can still leave the player unchanged.
    Timer { id: transportTimeout; interval: 4000; onTriggered: sessionModel.rejectTransport() }
    Timer {
        interval: voicedSaver ? 1000 : centerOpen ? 2000 : 5000
        triggeredOnStart: true
        running: !!host && host.onTv && (!host.away || centerOpen || voicedSaver) && !previewMedia && !!host.luna
        repeat: true
        onTriggered: sessionModel.refreshMedia()
    }
    readonly property bool mediaActive: !!(media && media.active)
}
