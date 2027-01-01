const fs=require('fs'),vm=require('vm'),assert=require('assert');
const s=require('../launcher-source.cjs');
const launcher=fs.readFileSync(require('path').join(__dirname,'../../app/Launcher.qml'),'utf8');
const handoffSource=fs.readFileSync(require('path').join(__dirname,'../../app/shell/AppHandoff.qml'),'utf8');
function fn(n,source=s){let a=source.indexOf('function '+n+'(');assert(a>=0,n);let b=source.indexOf('{',a),d=1,i=b+1;for(;d;i++){if(source[i]==='{')d++;if(source[i]==='}')d--;}return source.slice(a,i);}
const c={Cat:{SETTINGS_ID:"settings",ESCAPE_ID:"escape"}}; vm.createContext(c);
const main=fs.readFileSync(require('path').join(__dirname,'../../app/main.qml'),'utf8');
assert(!/luna:\s*luna\s*(?:\n|$)/.test(launcher),'Home.luna must not bind to itself');
assert(/property var lunaClient:\s*null/.test(main) && /id:\s*makeClient;\s*LunaClient\s*\{/.test(main));
assert(/lunaClient\s*=\s*makeClient\.createObject\(win\)/.test(fn('startInterface', main)));
assert(/luna:\s*runtime\.win\.lunaClient/.test(launcher));
// Only a fully visible Home icon can supply the origin of an application launch.
const layout=vm.createContext({width:1920,height:1080,settings:{open:false},carouselFull:false,
    tileBounds:tile=>tile.bounds});
vm.runInContext(fn('launchBounds'),layout);
const tile={visible:true,opacity:1,bounds:{x:90,y:930,width:250,height:150}};
assert.equal(layout.launchBounds(tile),tile.bounds);
tile.bounds.y=1005;
assert.equal(layout.launchBounds(tile),null);
tile.bounds.y=930; layout.carouselFull=true;
assert.equal(layout.launchBounds(tile),null);
let launched;
{
    const session = fs.readFileSync(require('path').join(__dirname, '../../app/home/AppTransitionSession.qml'),'utf8');
    const poster = {posterKey:'episode-1'};
    const face = {wall:true,visible:true,scene:{appId:'amazon'},focusedPoster:()=>poster};
    const state = vm.createContext({
        mode:'shelf',style:'row',settings:{open:false},surface:{shelves:{current:0},faceAt:()=>face},
        appById:{amazon:{id:'amazon'}}, tileBounds:()=>({width:300,height:450}),
        watchdog:{stop(){}},replyDeadline:{stop(){}},earlyReturn:{stop(){}},
        destination:null,covered:true,Date:{now:()=>15000},externalTransitionStarted(){},
        resolveReturnTarget(id,local,key) {
            return (key && state.posterTarget(id,key)) || {tile,bounds:tile.bounds};
        }
    });
    vm.runInContext(fn('posterTarget'),state);
    vm.runInContext(fn('returnHome',session),state);
    function land(id,until) {
        Object.assign(state,{app:{id},untargeted:false,posterReturn:{appId:'amazon',key:'episode-1',until}});
        assert(state.returnHome(true));
        assert.equal(state.posterReturn,null);
        return state.originTile;
    }
    assert.equal(land('amazon',15000),poster);
    assert.equal(land('amazon',14999),tile);
    assert.equal(land('netflix',16000),tile);
    poster.posterKey='episode-2';
    assert.equal(land('amazon',16000),tile);
    console.log('PASS: poster return deadline, app identity and replaced content');
}
const settingsSounds=[];
c.away=false;
c.previewReturn=false;
c.installed={};
c.access={guardApp:(_id,action)=>action()};
const animated=[];
c.handoff={openExternal(id, dispatch){animated.push(id);dispatch(1);}};
c.appMotion={resolveLaunch(ticket, success, title, detail) {
    assert.equal(ticket,1);
    if (!success) alerts.push([title,detail]);
    return true;
}};
c.navigationFeedback={applicationStep:forward=>settingsSounds.push(forward)};
c.luna={call(uri,payload,done){launched={uri,payload};if(done)done({returnValue:true});}};
c.Store={set(){}};
c.Ui={text:(key,name)=>key.replace('%1',name),appName:app=>app.name};
let alerts=[];
c.confirmDialog={alert:(title,detail)=>alerts.push([title,detail])};
for(const name of ['call','requestAppLaunch','launch','nonCardTarget','openTarget','startTarget','launchTarget','reportFailure','serviceErrorDetail']) vm.runInContext(fn(name),c);
// The protected launch must not dispatch until its own challenge succeeds.
const previousGuard = c.access.guardApp;
let authorized;
c.access.guardApp=(id,action)=>{ assert.equal(id,'netflix'); authorized=action; };
c.launch({id:'netflix',name:'Netflix'});
assert.equal(launched,undefined);
authorized();
c.access.guardApp=previousGuard;
assert.equal(launched.uri,'luna://com.webos.applicationManager/launch');
assert.equal(launched.payload.id,'netflix');
assert.equal(launched.payload.noSplash,true);
assert.equal(launched.payload.spinner,false);
console.log('PASS: unambiguous QML service binding and launch dispatch');

// A recent task starts its launch on selection, without waiting for expansion
// or making the application launch sound. Home stays inside the switcher.
{
    const events=[];
    const recents=vm.createContext({
        appId:'launcher', previewReturn:false,
        launchCover:{begin(id){events.push(['cover',id]);},generation:1},
        switcher:{expand(){events.push('expand');},exitToHome(){events.push('home');}},
        call(uri,data,done){events.push([uri,data.id,data.noSplash,data.spinner]);done({returnValue:true});}
    });
    recents.home=recents;
    vm.runInContext(fn('requestAppLaunch'),recents);
    vm.runInContext(fn('resumeTask',handoffSource),recents);
    recents.resumeTask({id:'netflix'});
    assert.deepEqual(events,[['cover','netflix'],'expand',['luna://com.webos.applicationManager/launch','netflix',true,false]]);
    events.length=0;
    recents.resumeTask({id:'launcher'});
    assert.deepEqual(events,['home']);
    const link={id:'amazon',launchPointId:'amazon_default',params:{contentTarget:'title-id'}};
    recents.call=(uri,data)=>{assert.deepEqual(data.params,link.params);assert.equal(data.launchPointId,link.launchPointId);};
    recents.requestAppLaunch(link);
    assert(!Object.hasOwn(link,'noSplash'));
}

// A return uses the most recent foreground visit, even if another app
// originally opened the cover. Old LS2 snapshot replies cannot replace its image.
{
    const returns=[];
    let reply;
    const ctx=vm.createContext({
        home:{
            appById:{kodi:{id:'kodi'}}, nonCardTarget:()=>false,
            call(uri,params,done){reply=done;}
        },
        transition:{phase:'covered',covered:true,app:{id:'netflix'},serial:1,
            returnExternal(...args){returns.push(args);}},
        frameRecord:()=>({visit:7,id:'kodi'}),lastReturnVisit:3,nativeFrames:true,
        knownFrame:id=>id+'.jpg',systemFrames:{}
    });
    for(const name of ['returnCard','readRecentFrame']) vm.runInContext(fn(name,handoffSource),ctx);
    ctx.readRecentFrame(1,'netflix');
    ctx.returnCard();
    assert.equal(ctx.lastReturnVisit,7);
    assert.equal(returns[0][0].id,'kodi');
    assert.deepEqual(returns[0].slice(1),['kodi.jpg',true]);
    ctx.transition.serial++;
    reply({recentsAppList:[{appId:'netflix',cardSnapShotFilePath:'/old.jpg'}]});
    assert.deepEqual(ctx.systemFrames,{});
}

// Land on the returning app's settled focus pose, even if another app was selected.
{
    const tile = {visible: true, departing: false};
    const landing = {y: 800, height: 184};
    let measuredFocus;
    const state = vm.createContext({
        settings: {open: false}, carouselFull: false, height: 1080, mode: 'home',
        selected: 0, grid: false, apps: [{id: 'netflix'}, {id: 'kodi'}],
        folderGrid: {shown: false}, launchTile: () => tile, row: () => 0,
        setMode(next) { state.mode = next; }, drawerTravel: {stop() {}}, followFocus() {},
        tileBounds(_, focused) {
            if (!focused) return {y: 823, height: 150};
            measuredFocus = state.selected;
            return landing;
        }
    });
    vm.runInContext(fn('returnTarget'), state);
    assert.equal(state.returnTarget('kodi').bounds, landing);
    assert.equal(measuredFocus, 1);
    state.folderGrid = {shown: true, selected: 0, members: [{id: 'netflix'}, {id: 'kodi'}]};
    assert.equal(state.returnTarget('kodi').tile, tile);
    assert.equal(state.folderGrid.selected, 1);
    state.tileBounds = () => ({y: 1054, height: 150});
    assert.equal(state.returnTarget('kodi'), null);
}

const catalog=vm.createContext({});
vm.runInContext(fs.readFileSync(require('path').join(__dirname,'../../app/data/Catalog.js'),'utf8').replace('.pragma library',''),catalog);
// Imported layout on another TV. Ignore missing IDs and preserve the relative order of new apps.
{
    const installed=Object.fromEntries(['extra','a','hidden','b','inside'].map(id=>[id,{visible:true,title:id}]));
    const state={order:['b','gone','folder','hidden','a'],hidden:['hidden'],seen:{a:'shown'}};
    const layout=catalog.arrange(installed,state,[],{folders:[{id:'folder',members:['gone','inside'],name:'TV'}]});
    assert.deepEqual(Array.from(layout.apps,x=>x.id).filter(id=>id!==catalog.SETTINGS_ID),['b','folder','a','extra']);
    assert.equal(layout.apps[1].members.length,1);
}
{
    const app = {id:'sample', name:'Sample', shelfIcon:'system.png'};
    const art = {background:'sky.jpg'};
    const opts = {customIcons:{sample:art},layers:{sample:{tile:'tile.png',planes:['plane.png'],mark:'brand.png'}}};
    const backgroundOnly = catalog.withArt(app, {}, opts);
    assert.equal(backgroundOnly.shelf,'sky.jpg');
    assert(!backgroundOnly.brand && !backgroundOnly.shelfIcon);
    assert.equal(backgroundOnly.tile,'tile.png');
    art.icon='new.png';
    const replaced = catalog.withArt(app, {}, opts);
    assert.equal(replaced.icon,'new.png');
    assert.equal(replaced.shelf,'sky.jpg');
    assert(!replaced.planes && !replaced.tile);
    art.iconStamp='123-4';
    const refreshed=catalog.withArt(app, {}, opts);
    assert.notEqual(refreshed.icon, replaced.icon);
    assert.equal(refreshed.shelf, replaced.shelf);
}
const airplayInfo={title:'AirPlay',visible:false,systemApp:true,tileIcon:'appicons/airplay.png'};
function airplayLayout(state, folders=[]) {
    return catalog.arrange({airplay:airplayInfo},state,[],{folders});
}
assert.equal(catalog.knownApp('airplay'),null);
assert(!catalog.arrange({}, {}, [], {}).candidates.some(app=>app.id==='airplay'));
const fresh=airplayLayout({});
const receiver=fresh.candidates.find(app=>app.id==='airplay');
assert(receiver.systemEntry && !fresh.apps.some(app=>app.id==='airplay'));
assert.equal(receiver.shelfIcon,catalog.dataUrl(airplayInfo.tileIcon));
assert(airplayLayout({order:['airplay']}).apps.some(app=>app.id==='airplay'));
assert(!airplayLayout({order:['airplay'],hidden:['airplay']}).apps.some(app=>app.id==='airplay'));
assert(airplayLayout({},[{id:'folder',name:'TV',members:['airplay']}]).apps.some(app=>app.folder && app.members[0].id==='airplay'));
c.launch(receiver);
assert.equal(launched.uri,'luna://airplay.service/showAirplayPage');

const browser='com.webos.app.browser', oldBrowser='com.webos.app.tinybrowser';
const inventory={
    [browser]:{title:'Web 浏览器',visible:true,systemApp:true},
    [oldBrowser]:{title:'tinybrowser',visible:false,systemApp:true},
    [catalog.APP_STORE_ID]:{visible:true,systemApp:true},
    netflix:{visible:true,systemApp:false}, amazon:{visible:true,systemApp:false}
};
const catalogueFor=state=>catalog.arrange(inventory,state,[],{});
const entry=(result,id)=>result.candidates.find(app=>app.id===id);
const firstRun=catalogueFor({});
assert.equal(catalog.knownApp(browser),null);
assert.equal(entry(firstRun,browser).systemEntry,true);
assert.equal(entry(firstRun,browser).name,'Web 浏览器');
assert(!firstRun.apps.some(app=>app.id===browser));
assert(!entry(firstRun,oldBrowser));
assert.equal(entry(firstRun,catalog.APP_STORE_ID).systemEntry,false);
assert.equal(entry(firstRun,'netflix').systemEntry,false);
assert.equal(entry(firstRun,'amazon').style,'row');
const ordered=catalogueFor({order:[oldBrowser,'netflix',browser]});
assert.deepEqual(Array.from(ordered.apps.slice(0,2),app=>app.id),['netflix',browser]);
assert.equal(ordered.apps.filter(app=>app.id===browser).length,1);
assert(!catalogueFor({order:[browser],hidden:[browser]}).apps.some(app=>app.id===browser));
inventory.netflix.systemApp=true;
const systemNetflix=entry(catalogueFor({}),'netflix');
assert(systemNetflix.systemEntry);
assert.equal(systemNetflix.tmdb,8);
assert.equal(systemNetflix.style,'carousel');
inventory.netflix.visible=false;
assert(!entry(catalogueFor({}),'netflix'));

c.onTv = true;
c.prefs = {};
vm.runInContext(fn('openTvSettings'), c);
c.openSettings = () => { launched = {local: true}; };
c.launch({id: 'settings'});
assert.equal(launched.local, true);
c.prefs.settingsDestination = 'System Settings';
c.launch({id: 'settings'});
assert.equal(launched.payload.id, 'com.palm.app.settings');
assert(!animated.includes('com.palm.app.settings'));
c.launchTarget('System Home Screen',{id:c.Cat.ESCAPE_ID});
assert.equal(launched.payload.id,c.Cat.ESCAPE_ID);
assert(!animated.includes(c.Cat.ESCAPE_ID));
c.prefs.settingsDestination = 'Quick Settings';
c.launch({id: 'settings'});
assert.equal(launched.uri, 'luna://com.webos.applicationManager/launch');
assert.equal(launched.payload.id, 'com.webos.app.quicksettings');
assert(!animated.includes('com.webos.app.quicksettings'));
assert.deepEqual(settingsSounds,[]);
c.prefs.settingsDestination = 'Launcher Settings';
c.launch({id: 'settings'});
assert.equal(launched.local, true);

// Exercise the launch paths with real service reply shapes, including the second AirPlay request.
const service=c.luna;
let replies=[];
c.luna={call(uri,payload,done){assert(replies.length);done(replies.shift());}};
replies=[{returnValue:false,errorText:'app does not exist'}];
c.launch({id:'netflix',name:'Netflix'});
assert.deepEqual(alerts.pop(),['Unable to Open “Netflix”','This app isn’t installed.']);
replies=[null];c.openTvSettings();
assert.deepEqual(alerts.pop(),['Unable to Open System Settings','Try again later.']);
c.prefs.settingsDestination='Quick Settings';
replies=[{returnValue:false,errorText:'permission denied'}];c.launch({id:'settings'});
assert.deepEqual(alerts.pop(),['Unable to Open Quick Settings','The TV didn’t allow this action.']);
replies=[{returnValue:false},{returnValue:true}];c.launch(receiver);assert.equal(alerts.length,0);
replies=[{returnValue:false,errorText:'unsupported'},{}];c.launch(receiver);
assert.deepEqual(alerts.pop(),['Unable to Open “AirPlay”','This TV doesn’t support this action.']);
c.luna=null;c.openTvSettings();
assert.deepEqual(alerts.pop(),['Unable to Open System Settings','Try again later.']);
c.luna=service;
assert.equal(c.serviceErrorDetail({errorText:'Application manager service not found'}),'Try again later.');
assert.equal(c.serviceErrorDetail({errorText:'Request timed out'}),'The TV didn’t respond.');

Object.assign(c, {mode: 'shelf', style: 'carousel', apps: [{id: 'netflix'}],
    shelfApp: 0, pill: 0, carouselFull: true, filmTurning: false, filmDetails: false, pagerIdle: {arm() {}},
    pressTarget: '', pressTimer: {restart() {}}});
vm.runInContext(fn('press'), c);
c.TopShelf=vm.createContext({});
const pressedApps=[];
c.launch=app=>pressedApps.push(app.id);
vm.runInContext(fs.readFileSync(require('path').join(__dirname,'../../app/data/TopShelf.js'),'utf8').replace('.pragma library',''),c.TopShelf);
c.shownScene = {appId: 'amazon', item: {name: 'Old title'}};
c.press();
assert.equal(c.pressTarget, '');
c.shownScene = {appId: 'netflix', item: {name: 'Visible title'}};
c.filmTurning = true;
c.press();
assert.equal(c.filmDetails, false);
c.filmTurning = false;
c.press();
assert.equal(c.filmDetails, true);
assert.deepEqual(pressedApps, []);
c.pill = 1;
c.press();
assert.equal(c.pressTarget, 'info');
assert.deepEqual(pressedApps, ['netflix']);
c.pill = 0;
c.press();
assert.equal(c.pressTarget, 'play');
assert.deepEqual(pressedApps, ['netflix','netflix']);
console.log('PASS: settings destinations and displayed title actions');

const records={tasks:{apps:['kodi','netflix','music'],visits:{kodi:13,netflix:12,music:9}},foreground:{visit:10}};
let taskRows,origin,opened=true;
const tasks=vm.createContext({
    Cat:c.Cat, Ui:{text:t=>t}, transition:{drawsCard:false},
    home:{appId:'launcher',settingsOpenNow:()=>opened,closeSettings(){opened=false;},
          dismissCenterForTasks(){},nonCardTarget:()=>false,forceActiveFocus(){}},
    Store:{get:()=>hiddenTasks,set:()=>{}}, frameRecord:key=>records[key],
    switcher:{present(rows,from){taskRows=rows;origin=from;}}
});
const hiddenTasks={};
vm.runInContext(['rememberSettings','openRecentTasks','visibleHistory','dismissTask'].map(n=>fn(n,handoffSource)).join('\n'),tasks);
tasks.taskInfo=id=>({id});
tasks.rememberSettings();
tasks.openRecentTasks('');
assert.equal(origin,'settings');
assert.deepEqual(Array.from(taskRows,r=>r.id),['launcher','settings','kodi','netflix','music']);
tasks.openRecentTasks('kodi');
assert.deepEqual(Array.from(taskRows,r=>r.id),['launcher','kodi','netflix','settings','music']);
assert.equal(vm.runInContext('('+fn('taskInfo',handoffSource)+')("settings").name',tasks),'Launcher Settings');
console.log('PASS: separate launcher settings task and external activation order');

// Home may carry an explicit empty image after a protected or timed-out
// capture. That must never resolve to the previous visit's recent image.
{
    const received = [];
    const ret = vm.createContext({
        frameDirectory: 'file:///frames/', nativeFrames: true,
        lastReturnVisit: 0, frameRecord: () => ({visit: 21, id: 'kodi'}),
        knownFrame: () => 'old.jpg',
        home: {appById: {}, nonCardTarget: () => false},
        transition: {phase:'covered', covered:true, app:{id:'other'},
            returnExternal:(entry,image) => received.push([entry.id,image])}
    });
    vm.runInContext(['returnImage','returnCard'].map(n=>fn(n,handoffSource)).join('\n'),ret);
    ret.returnCard('kodi','kodi-1.jpg');
    ret.returnCard('kodi','other-1.jpg');
    ret.returnCard('kodi','');
    assert.deepEqual(received,[['kodi','file:///frames/kodi-1.jpg'],['kodi',''],['kodi','']]);
    assert.equal(ret.returnImage('../kodi','../kodi-0.jpg'),'');
}
console.log('PASS: no stale artwork after missing or mismatched return capture');

records.running={apps:['kodi']};
let closed=[];
tasks.home.call=(uri,body,cb)=>{assert.match(uri,/closeByAppId$/);closed.push(body.id);cb({returnValue:true})};
tasks.dismissTask({id:'launcher'});
tasks.dismissTask({id:'settings',settings:true});
tasks.dismissTask({id:'kodi'});
tasks.dismissTask({id:'music'});
tasks.openRecentTasks('');
assert.deepEqual(closed,['kodi']);
assert.deepEqual(Array.from(taskRows,r=>r.id),['launcher','netflix']);
records.tasks.visits.kodi++;
tasks.openRecentTasks('');
assert.deepEqual(Array.from(taskRows,r=>r.id),['launcher','kodi','netflix']);
console.log('PASS: dismiss, protect Home, skip stopped tasks, restore on new visit');

// A transient focus event from closing an overlay must not reactivate Home.
{
    const source=fs.readFileSync(require('path').join(__dirname,'../../app/platform/webos/OverlayCoordinator.qml'),'utf8');
    let reply, count=0, focus=0;
    const context=vm.createContext({
        activationGeneration:0, card:{active:true,appId:'launcher',ready:true},
        view:{becameActive(){count++},recentCoverReleased(){},forceActiveFocus(){focus++},checkUnmappedLaunch(){}},
        client:{call(uri,params,cb){reply=cb}},cover:{engaged:false}
    });
    for(const n of ['confirmHomeActive','activeChanged','released'])vm.runInContext(fn(n,source),context);
    function foreground(id){return {returnValue:true,foregroundAppInfo:[{appId:id,primary:true,windowType:'_WEBOS_WINDOW_TYPE_CARD'}]};}
    context.activeChanged(); reply(foreground('netflix')); assert.equal(count,0);
    context.activeChanged(); context.released(true); reply(foreground('launcher'));
    assert.equal(focus,0); assert.equal(count,0);
    context.activeChanged(); reply(foreground('launcher')); assert.equal(count,1);
    context.released(false); assert.equal(focus,1);
}
console.log('PASS: overlay focus, stale foreground reply and handoff ownership');
