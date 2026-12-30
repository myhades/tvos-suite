const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const m = {};
vm.runInNewContext(fs.readFileSync(require.resolve("../../app/data/MediaSessions.js"), "utf8"), m);
const row = {appId:"spotify-beehive", playState:"playing", type:"media", mediaId:"a"};
const catalog = {"spotify-beehive":{name:"Spotify"}};
const session = m.current({foregroundAppInfo:[row]}, "", catalog);
assert.equal(session.name, "Spotify");
assert.equal(session.playing, true);
assert.equal(session.title, "");
assert.equal(m.withTiming(session, {returnValue:false}).duration, 0);
const timed = m.withTiming(session, {returnValue:true, data:{currentTime:1530,
    sourceInfo:{duration:9000, metadata:{title:"Example",artist:"Artist"}}}});
assert.equal(timed.title,"Example");
assert.equal(timed.position,1530);
assert.equal(timed.artist,"Artist");
row.playState = "paused";
assert.equal(m.current({foregroundAppInfo:[row]},"a",catalog).playing,false);
assert.equal(m.current({foregroundAppInfo:[]},"a",catalog).active,undefined);
console.log("PASS: foreground metadata, missing timing, pause and exit");

const sample = overrides => m.current({foregroundAppInfo:[{...row,playState:"playing",...overrides}]}, "", catalog);
const sparse = sample({mediaId:undefined});
assert.equal(sparse.active,true);
assert.equal(sparse.canToggle,false);
assert.equal(sparse.position,-1);
assert.equal(sample({canPause:false}).canToggle,false);
assert.equal(sample({playState:"paused",canPlay:false}).canToggle,false);
assert.equal(sample({supportedActions:["play"]}).canToggle,false);
assert.equal(sample({supportedActions:["pause"]}).canToggle,true);
assert.equal(sample({duration:1234,currentTime:null}).position,-1);
assert.equal(sample({duration:"1234",currentTime:"0"}).position,0);
assert.equal(sample({playState:"stopped"}).active,undefined);
const partial=sample({metadata:{title:"Title",artwork:[{src:"file:///art.png"}]}});
m.supplement(partial, {pipelines:[
    {appId:"other",id:"a",artist:"Wrong app"},
    {id:"b",artist:"Wrong pipeline"},
    {id:"a",sourceInfo:{metadata:{artist:"Artist"}},duration:60000}
]});
assert.equal(partial.art,"file:///art.png");
assert.equal(partial.artist,"Artist");
assert.equal(partial.duration,60000);
assert.equal(m.withTiming(partial,{returnValue:true,data:"bad json"}).title,"Title");
assert.equal(m.withTiming(partial,{returnValue:true,data:{mediaId:"b",currentTime:42}}).position,-1);
assert.equal(m.withTiming(partial,{returnValue:true,data:'{"currentTime":0}'}).position,0);
console.log("PASS: missing controls, partial metadata, source isolation and unknown vs zero time");

// Run the actual QML command handlers with a simulated Luna service.
const home = fs.readFileSync(require.resolve("../../app/shell/MediaSession.qml"),"utf8");
const ctx = {media:{}, mediaActive:true, previewMedia:false, transportSerial:0,
    pendingTransport:"", rejectedTransport:"", transportTimeout:{restart(){},stop(){}},
    call(uri,params,done){ctx.last={uri,params,done};}};
for (const name of ["transportKey","publishSession","toggleMediaPlayback","rejectTransport"]) {
    const start=home.indexOf("    function "+name+"(");
    assert.ok(start>=0);
    vm.runInNewContext(home.slice(start, home.indexOf("\n    }",start)+6),ctx);
}
ctx.publishSession(sparse);
ctx.toggleMediaPlayback();
assert.equal(ctx.last,undefined);
ctx.publishSession(sample({}));
ctx.toggleMediaPlayback();
assert.ok(ctx.last.uri.endsWith("/pause"));
ctx.last.done({returnValue:false});
ctx.publishSession(sample({}));
assert.equal(ctx.media.canToggle,false);
ctx.publishSession(sample({mediaId:"b",playState:"paused"}));
ctx.toggleMediaPlayback();
assert.ok(ctx.last.uri.endsWith("/play"));
ctx.rejectTransport();
assert.equal(ctx.media.canToggle,false);
ctx.publishSession(sample({mediaId:"c"}));
assert.equal(ctx.media.canToggle,true);
ctx.toggleMediaPlayback();
ctx.publishSession(sample({mediaId:"d"}));
ctx.last.done({returnValue:false});
assert.equal(ctx.media.canToggle,true);
console.log("PASS: transport denial, timeout, new session and late replies");
