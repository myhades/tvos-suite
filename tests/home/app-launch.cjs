const fs=require('fs'),vm=require('vm'),assert=require('assert');
const s=fs.readFileSync(require('path').join(__dirname, '../../app/home/Home.qml'),'utf8');
function fn(n){let a=s.indexOf('function '+n+'('),b=s.indexOf('{',a),d=1,i=b+1;for(;d;i++){if(s[i]==='{')d++;if(s[i]==='}')d--;}return s.slice(a,i);}
const c={Cat:{SETTINGS_ID:"settings",ESCAPE_ID:"escape"}}; vm.createContext(c);
const main=fs.readFileSync(require('path').join(__dirname,'../../app/main.qml'),'utf8');
assert(!/luna:\s*luna\s*(?:\n|$)/.test(main),'Home.luna must not bind to itself');
assert(/id:\s*lunaClient/.test(main)&&/luna:\s*lunaClient/.test(main));
let launched;
const settingsSounds=[];
c.navigationFeedback={settingsStep:forward=>settingsSounds.push(forward)};
c.luna={call(uri,payload,done){launched={uri,payload};if(done)done({returnValue:true});}};
c.Store={set(){}};
c.Ui={text:(key,name)=>key.replace('%1',name),appName:app=>app.name};
let alerts=[];
c.confirmDialog={alert:(title,detail)=>alerts.push([title,detail])};
for(const name of ['call','launch','launchTarget','reportFailure','serviceErrorDetail']) vm.runInContext(fn(name),c);
c.launch({id:'netflix',name:'Netflix'});
assert.equal(launched.uri,'luna://com.webos.applicationManager/launch');
assert.equal(launched.payload.id,'netflix');
console.log('PASS: unambiguous QML service binding and launch dispatch');

const catalog=vm.createContext({});
vm.runInContext(fs.readFileSync(require('path').join(__dirname,'../../app/data/Catalog.js'),'utf8').replace('.pragma library',''),catalog);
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
assert.equal(launched.payload.id, 'com.palm.app.settings');
c.prefs.settingsDestination = 'Quick Settings';
c.launch({id: 'settings'});
assert.equal(launched.uri, 'luna://com.webos.applicationManager/launch');
assert.equal(launched.payload.id, 'com.webos.app.quicksettings');
assert.deepEqual(settingsSounds,[true,true]);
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
assert.deepEqual(alerts.pop(),['Unable to Open “System Settings”','Unknown error.']);
c.prefs.settingsDestination='Quick Settings';
replies=[{returnValue:false,errorText:'permission denied'}];c.launch({id:'settings'});
assert.deepEqual(alerts.pop(),['Unable to Open “Quick Settings”','The TV didn’t allow this action.']);
replies=[{returnValue:false},{returnValue:true}];c.launch(receiver);assert.equal(alerts.length,0);
replies=[{returnValue:false,errorText:'unsupported'},{}];c.launch(receiver);
assert.deepEqual(alerts.pop(),['Unable to Open “AirPlay”','This TV doesn’t support this action.']);
c.luna=null;c.openTvSettings();
assert.deepEqual(alerts.pop(),['Unable to Open “System Settings”','Can’t connect to the TV service.']);
c.luna=service;
assert.equal(c.serviceErrorDetail({errorText:'Application manager service not found'}),'Can’t connect to the TV service.');
assert.equal(c.serviceErrorDetail({errorText:'Request timed out'}),'The TV didn’t respond.');

Object.assign(c, {mode: 'shelf', style: 'carousel', apps: [{id: 'netflix'}],
    shelfApp: 0, pill: 0, carouselFull: true, filmTurning: false, filmDetails: false, pagerIdle: {arm() {}},
    pressTarget: '', pressTimer: {restart() {}}});
vm.runInContext(fn('press'), c);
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
assert.equal(c.pressTimer.app, undefined);
c.pill = 1;
c.press();
assert.equal(c.pressTarget, 'info');
assert.equal(c.pressTimer.app.id, 'netflix');
c.pill = 0;
c.press();
assert.equal(c.pressTarget, 'play');
assert.equal(c.pressTimer.app.id, 'netflix');
console.log('PASS: settings destinations and displayed title actions');
