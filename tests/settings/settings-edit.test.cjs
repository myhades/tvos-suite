const fs=require('fs'),vm=require('vm'),assert=require('assert');
const pagesSource=fs.readFileSync(require('path').join(__dirname, '../../app/settings/SettingsCatalog.qml'),'utf8');
const s=pagesSource+'\n'+require('../launcher-source.cjs');
function fn(n,text=s){let a=text.indexOf('function '+n+'('),b=text.indexOf('{',a),d=1,i=b+1;for(;d;i++){if(text[i]==='{')d++;if(text[i]==='}')d--;}return text.slice(a,i);}
const Qt={Key_Left:1,Key_Right:2,Key_Up:3,Key_Down:4,Key_Return:5,Key_Back:6};
const c={Qt,Ui:{text:s=>s,appName:a=>a.name},confirmDialog:{blocking:false},touchEditTimer(){},restoringMenuFocus:false,folderGrid:{blocking:false},shelfApp:0,shelfTimer:{stop(){}},revealTimer:{running:true,index:0},armReveal(){},apps:[{id:'a'},{id:'b'},{id:'c'},{id:'hdmi',fixed:true}],selected:0,cols:6,editing:false,visualEdit:false,settings:{open:true},appMenu:{shown:false},Cat:{movable:a=>a&&!a.fixed},closeSettings(){c.settings.open=false},pressTimer:{stop(){}},holdTimer:{stop(){}},setMode(m){c.mode=m},render(){},tileAt:()=>null,bumpTile(){},appModel:{move(){}},saveOrder(){c.saved=c.apps.map(a=>a.id).join(',')},row:i=>Math.floor(i/6),move(dx,dy){c.selected=Math.max(0,Math.min(c.apps.length-1,c.selected+dx+dy*6))},isBack:k=>k===6,isOk:k=>k===5,okSuppress:false,okGap:{running:false,stop(){}},lastMove:0};
c.host=c;
c.access={enforced:false,rules:{},blocked:()=>false};
c.supports=()=>true;
c.operationLocked=false;
c.settingsPages=c;
Object.defineProperties(c, {
    clockDisplay:{get(){return c.clock;}},
    view:{get(){return c.settingsView;}},
    refreshTask:{get(){return c.iconRefresh;}}
});
c.legalLoader={item:null};
c.shownScene=null;
c.tileFocusStep=0;
c.renameAfterMenu='';
c.backdrop={discardPending() {}};
c.commitShelf=()=>{c.shelfApp=c.selected;};
c.dragScene=null;
c.sceneFor=index=>({appId:c.apps[index].id, key:c.apps[index].id});
Object.defineProperty(c,'editing',{get(){return !!this.dragScene;}});
vm.createContext(c);for(const n of ['startVisualEdit','chooseEditApp','startEditing','finishEditing','moveGrabbedApp','editKey','keyDown','pageFor'])vm.runInContext(fn(n),c);
c.candidates=[];c.isHidden=()=>false;c.onTv=true;
c.iconRefresh={busy:false,begin(){this.busy=true;}};
c.navigationFeedback={applicationStep(){}};
vm.runInContext(fn('updateIconResources'),c);
Object.assign(c,{prefs:{},initial:'',version:'2.1',asHome:false,openTvSettings(){},openSystemHome(){}});
function qmlLibrary(file, imports={}) {
    const context=vm.createContext(imports);
    vm.runInContext(fs.readFileSync(require('path').join(__dirname,'../../app',file),'utf8').replace('.pragma library','').replace(/^\.import .*$/gm,''),context);
    return context;
}
const {localized}=require('../data/locales.cjs');
c.Messages=localized('data/Messages.js');c.Regions=localized('data/Regions.js');
const {inputIcon,inputIcons}=qmlLibrary('data/Catalog.js');
Object.assign(c.Cat,{inputIcon,inputIcons});
c.AppNameOrder=qmlLibrary('data/AppNameOrder.js',{Pinyin:qmlLibrary('data/PinyinData.js')});
c.storeState=()=>({hidden:[]});c.Cat.isHidden=(id,state)=>state.hidden.includes(id);
for(const n of ['settingsAppRows','visibilityLabel','sourceVisibilityLabel']) vm.runInContext(fn(n),c);
c.Locale=qmlLibrary('data/Locale.js',{Regions:c.Regions,Messages:c.Messages});
c.tvRegion='DE';c.applyLocale=()=>{};c.tmdbKey='';
for(const n of ['regionLabel','localeOptions']) vm.runInContext(fn(n),c);
c.Ui.language='de';c.prefs.uiLanguage='de';c.tvLanguage='en';
c.Ui.languageName=tag=>({de:'Deutsch',en:'English',auto:'Sprache des Fernsehers'})[tag]||tag;
c.Ui.localizedLanguageName=tag=>c.Messages.format(c.Ui.language,({de:'German',en:'English'})[tag]||tag);
c.tvTimeFormat='HH24';c.clock={update(){}};c.onOff=v=>v?'On':'Off';
vm.runInContext(fn('choicePage'),c);
const pages=id=>c.pageFor(id).rows.map(r=>r.page).filter(Boolean);
c.remote=c;
c.remoteAvailable=true;
vm.runInContext(fn('remoteButton',fs.readFileSync(require('path').join(__dirname,'../../app/shell/RemoteInput.qml'),'utf8')),c);
c.remoteButtons={};
c.remoteActionLabel=v=>v;
c.sources=[];
assert.equal(c.pageFor('remote').title,'Remote and Devices');
assert.equal(c.pageFor('remote').rows[0].group,'Remote');
assert.deepEqual(Array.from(pages('remote')),['remote-buttons']);
assert.equal(c.pageFor('remote-buttons').title,'Button Customizations');
const remoteActions=()=>['remote','remote-buttons'].flatMap(id=>c.pageFor(id).rows.filter(r=>!r.hidden && !r.page));
const remoteValues=()=>remoteActions().map(r=>r.value);
assert.deepEqual(remoteValues(),['LG Magic Remote','On','Off','Off','Off']);
c.remoteButtons.home={enabled:true};
assert.equal(c.remoteButton('home').enabled,true);
c.remoteAvailable=false;
c.prefs.disablePointer=true;
c.remoteButtons.settings={enabled:true};
let homeAlerts=0;
c.requireDefaultHome=()=>{homeAlerts++;return false;};
assert.deepEqual(remoteValues(),['LG Magic Remote','Off','Off','Off','Off']);
for(const row of remoteActions()) row.act();
assert.equal(homeAlerts,5);
assert(c.prefs.disablePointer && c.remoteButtons.home.enabled && c.remoteButtons.settings.enabled);
c.remoteAvailable=true;
delete c.prefs.disablePointer;
c.remoteButtons={};
c.requestStandby=()=>{};
c.openLegal=()=>{};
const power=c.pageFor('top').rows.at(-1);
assert.equal(power.label,'Power Off');
assert(!power.page && !power.disclosure && power.act===c.requestStandby);
assert.deepEqual(Array.from(pages('top')),['preferences','accounts','av','saver','airplay-home','remote','ax:main','apps','network','system']);
assert(c.pageFor('top').rows.every(r=>!r.note));
c.profiles=[];
const accounts=()=>c.pageFor('accounts').rows;
assert.equal(accounts()[0].label,'Add Default Profile');
c.profiles=[{name:'Ada'},{name:'Sam'}]; c.activeProfile=1;
assert.deepEqual(Array.from(accounts(),r=>r.label),['Switch Current Profile','Choose Profile On Wake','Ada','Sam','Add New Profile']);
assert(c.pageFor('profile-switch').rows[1].checked);
assert.deepEqual(Array.from(c.pageFor(accounts()[2].page).rows,r=>r.label),['Name','Image','Delete Profile']);
assert(c.pageFor(accounts()[2].page).rows[2].destructive);
assert(c.pageFor(accounts()[3].page).rows[2].destructive);
{
    const profiles = [{name:'Ada',layout:{order:['a']}},{name:'Sam'}];
    let confirm, saved;
    const context = {
        profiles, activeProfile:1, prefs:{profiles}, currentSettingsPage:'profile:0', Qt, Ui:c.Ui,
        confirmDialog:{prepare(title,message,action,role,accept){
            assert(message.includes('all managed profiles'));
            assert.equal(role,'destructive');
            confirm=accept;
        },present(){}},
        Store:{get:()=>({language:'en'}),switchLayout(values){saved=values;return true;}},
        editing:false, folderGrid:{shown:false}, surface:null, settingsKey(){}
    };
    vm.runInNewContext(fs.readFileSync(require('path').join(__dirname,'../../app/profiles/ProfileActions.js'),'utf8'),context);
    context.askDelete(0);
    assert.equal(saved,undefined);
    confirm();
    assert.deepEqual(JSON.parse(JSON.stringify(saved)),{
        prefs:{language:'en',profiles:[],activeProfile:0,folders:[]},order:['a'],hidden:[],seen:{}
    });
}
c.profiles=[{name:'Ada'}];
assert.deepEqual(Array.from(accounts(),r=>r.label),['Ada','Add New Profile']);
const clicks=()=>c.pageFor('av').rows[1];
c.setPref=(name,value)=>{c.prefs[name]=value;};c.refreshSettings=()=>{};
assert.equal(c.pageFor('av').rows.length,3);
const output=c.pageFor('av').rows[0];
assert.equal(output.group,'Audio');
assert.equal(output.label,'Audio Output');
c.deviceStatus={activeOutput:'tv',outputs:[{id:'tv',label:'TV Speakers'},{id:'arc',label:'HDMI ARC'}],
    outputGlyph:id=>id,outputLabel(){return this.activeOutput;},chooseOutputId(id){this.activeOutput=id;}};
c.deviceStatus.localRoutes=c.deviceStatus.outputs;
c.deviceStatus.speakers=[{id:'airplay_test',label:'Dining Room'}];
c.deviceStatus.localEnabled=true;
c.deviceStatus.remoteOutputs=[]; c.deviceStatus.connectingOutputs=[];
c.deviceStatus.outputPending=()=>false;
c.deviceStatus.pickerRoutes=[c.deviceStatus.outputs[0],...c.deviceStatus.speakers];
c.deviceStatus.outputChecked=id=>c.deviceStatus.localEnabled && id===c.deviceStatus.activeOutput || c.deviceStatus.remoteOutputs.includes(id);
assert.equal(output.value(),'tv');
Object.assign(c,{audioCheck:0,currentSettingsPage:'audioOutput',previewReturn:null,selectingAirPlay:false,
    maintenanceRequest:(action,params,done)=>done({component:null}),
    confirmDialog:{alert(title){c.audioWarning=title}}});
vm.runInContext(fn('selectAirPlayOutput'),c);
const outputRows=()=>c.pageFor(output.page).rows;
assert(outputRows()[0].checked);
assert(outputRows()[3].hidden);
outputRows()[2].act();
assert.equal(c.audioWarning,'AirPlay Speakers Not Installed');
assert(!c.selectingAirPlay && outputRows()[3].hidden);
c.maintenanceRequest=(action,params,done)=>done({component:'installed'});
outputRows()[2].act();
assert(!outputRows()[2].checked && !outputRows()[3].hidden);
c.selectingAirPlay=false;
c.deviceStatus.remoteOutputs=['airplay_test'];c.deviceStatus.localEnabled=false;
assert(!outputRows()[0].checked && outputRows()[2].checked && !outputRows()[3].hidden);
c.deviceStatus.remoteOutputs=[];c.deviceStatus.localEnabled=true;
assert.equal(c.pageFor(outputRows()[3].page).rows[1].label,'Dining Room');
assert.equal(output.value(),'tv');
outputRows()[1].act();
assert.equal(output.value(),'arc');
assert(outputRows()[1].checked && !outputRows()[0].checked);
const effects=()=>c.pageFor('av').rows[2];
assert.equal(effects().label,'Sound Effects and Music');effects().act();assert.equal(effects().value,'Off');
assert.equal(clicks().value,'On');
assert.equal(clicks().label,'Navigation Clicks');assert.equal(clicks().value,'On');
clicks().act();assert.equal(c.prefs.navigationClicks,false);assert.equal(clicks().value,'Off');
clicks().act();assert.equal(c.prefs.navigationClicks,true);assert.equal(clicks().value,'On');
c.companionSettings={enabled:true,paired:false};
assert.deepEqual(Array.from(pages('preferences').filter(Boolean)),['about','restrictions','privacy','legal']);
c.analyticsMode='off';
c.setAnalytics=mode=>{c.analyticsMode=mode;};
for (const [i,mode] of ['full','limited','off'].entries()) {
    c.pageFor('analytics').rows[i].act();
    assert.equal(c.analyticsMode,mode);
    assert.deepEqual(Array.from(c.pageFor('analytics').rows,r=>r.checked),[0,1,2].map(n=>n===i));
}
const general=c.pageFor('preferences').rows;
assert.equal(general[4].page,'legal');
const documents=[];
c.openLegal=doc=>documents.push(doc);
const legal=c.pageFor('legal').rows;
assert.deepEqual(Array.from(legal,r=>r.label),['Project Information','License']);
legal.forEach(r=>r.act());
assert.deepEqual(documents,[undefined,'license']);
const appearance = general[1];
assert.deepEqual(Array.from(appearance.choices), ['Automatic', 'Light', 'Dark']);
assert.equal(appearance.current, 'Automatic');
appearance.choose('Light');
assert.equal(c.pageFor('preferences').rows[1].value, 'Light');
const settingsApp=c.pageFor('apps').rows[0];
assert.equal(settingsApp.label,'Settings App');assert.equal(settingsApp.value,'Launcher Settings');assert(!settingsApp.group);
assert.deepEqual(Array.from(general.filter(r=>r.group),r=>r.group),['Language & Region','Device']);
assert(!general.some(row=>row.label==='Settings App'));
assert.equal(settingsApp.note,'Choose what the Settings app opens.');
const holdHint='Press and hold the Settings app to open Launcher Settings.';
assert.deepEqual(Array.from(c.choicePage(settingsApp).rows, row=>row.note),[holdHint,holdHint,'']);
assert(!general.some(r=>r.label==='Profile Initial'));
assert.equal(general[1].note,'Change the appearance of backgrounds and menus.');
assert.equal(general[5].group,'Language & Region');assert.equal(general[5].label,'Language');assert.equal(general[6].label,'Region');
const market=general[6];assert.deepEqual(Array.from(market.choices.slice(0,2)),['auto','DE']);
assert.equal(c.choicePage(market).twoLineRows,false);market.choose('HK');
assert.equal(c.pageFor('preferences').rows[6].value,'Hongkong');
const clockRow=()=>c.pageFor('preferences').rows[7];
assert.equal(clockRow().label,'Time Format');
assert(!clockRow().choices);assert.equal(clockRow().value,'12-Hour');
clockRow().act();assert.equal(c.prefs.clockMode,'24');assert.equal(clockRow().value,'24-Hour');
clockRow().act();assert.equal(c.prefs.clockMode,'12');assert.equal(clockRow().value,'12-Hour');
const picker=c.choicePage(general[5]), options=picker.rows;
assert(picker.twoLineRows);
assert.deepEqual(Array.from(options.slice(0,3),r=>[r.label,r.detail,r.checked]),[
    ['Sprache des Fernsehers','Englisch',false],['Deutsch','',true],['English','Englisch',false]
]);
assert.equal(options.filter(r=>r.checked).length,1);
options[2].pick();assert.equal(c.prefs.uiLanguage,'en');
options[0].pick();assert.equal(c.prefs.uiLanguage,'auto');
c.Ui.language='en';
const following=c.choicePage(c.pageFor('preferences').rows[5]).rows;
assert(following[0].checked);assert.equal(following[1].label,'English');assert(!following[1].checked);
c.sources=[{id:'hdmi',label:'HDMI 1'}];c.sourcePref=()=>({name:'Console'});
c.changeSource=(id,key,value)=>{c.sourceChange=[id,key,value];};
const sourceRow=()=>c.pageFor('remote').rows.find(r=>r.page==='source:hdmi');
assert.equal(sourceRow().group,'Input Sources');
assert(!sourceRow().restriction);
const originalSupports=c.supports;
c.supports=key=>key!=='remote';
assert.deepEqual(Array.from(pages('remote')),['source:hdmi']);
c.supports=originalSupports;
const [visibility,rename,icon]=c.pageFor('source:hdmi').rows;
const inputChoices=c.choicePage(icon).rows;
assert(inputChoices[0].checked);
inputChoices.find(row=>row.label==='Game Console').pick();
assert.deepEqual(c.sourceChange,['hdmi','icon','gameconsole']);
inputChoices[0].pick();
assert.deepEqual(c.sourceChange,['hdmi','icon','']);
assert.equal(visibility.label,'Visibility');assert.deepEqual(Array.from(visibility.choices),['Automatic','On','Off']);
const sourceOptions=c.choicePage(visibility).rows;
assert.deepEqual(Array.from(sourceOptions,row=>row.label),['Automatic','Shown','Hidden']);
sourceOptions[2].pick();assert.deepEqual(c.sourceChange,['hdmi','mode','Off']);
assert.equal(rename.note,'Leave blank to use the system name.');
assert.equal(rename.input.title,'Rename Input');assert.equal(rename.input.text,'Console');
rename.input.save('');assert.deepEqual(c.sourceChange,['hdmi','name','']);
const englishText=c.Ui.text;
c.Ui.text=(key,name)=>c.Messages.format('zh-Hans',key,name);
assert.equal(sourceRow().note,'“Console”未连接。');
for(const [mode,label] of [['Automatic','自动'],['On','显示'],['Off','隐藏']]){
    c.sourcePref=()=>({mode});
    const row=c.pageFor('source:hdmi').rows[0];
    assert.equal(sourceRow().value,label);assert.equal(row.value,label);
    assert.equal(c.choicePage(row).rows.find(option=>option.checked).label,label);
}
c.sources[0].connected=true;c.sourcePref=()=>({});
assert.equal(sourceRow().note,'“HDMI 1”已连接。');
c.Ui.text=englishText;
const maintenanceSource=fs.readFileSync(require('path').join(__dirname,'../../app/settings/MaintenanceCatalog.qml'),'utf8');
{
    const store=qmlLibrary('data/Store.js');
    const before={flag:false};
    store.cache.prefs=before;
    store.db={transaction(){throw Error('disk full');}};
    const source=file=>fs.readFileSync(require('path').join(__dirname,'../../app',file),'utf8');
    const prefs=vm.createContext({Store:store,flag:false});
    vm.runInContext(fn('save',source('data/Preferences.qml')),prefs);
    let failures=0;
    const session=vm.createContext({prefs,preferenceFailed(){failures++;}});
    vm.runInContext(fn('setPref',source('shell/LauncherSession.qml')),session);
    assert.strictEqual(session.setPref('flag',true),false);
    assert.equal(failures,1);
    assert(!prefs.flag && !before.flag && store.cache.prefs===before);
    store.db={transaction:write=>write({executeSql(){}})};
    assert(session.setPref('flag',true) && prefs.flag && store.cache.prefs.flag);
    const settings={open:false,stack:[{page:'top'},{page:'remote'},{protectedChoice:true}]};
    const nav=vm.createContext({settings,maintenancePages:{lockSharing(){}}});
    vm.runInContext(fn('leaveRestrictions',source('home/HomeSettingsActions.js')),nav);
    nav.leaveRestrictions();
    assert.equal(settings.stack.length,2);
    settings.stack.push({protectedChoice:false});
    nav.leaveRestrictions();
    assert.equal(settings.stack.length,3);
}
{
    let reply;
    const page=vm.createContext({demo:false,device:{},host:{maintenanceRequest(a,d,cb){reply=cb;},onOff:c.onOff},
        software:{row:()=>({})},Ui:{text:s=>s},job:'',serial:0,savingBeta:false,refresh(){}});
    for(const n of ['loadInfo','pageFor','updates','toggleBeta']) vm.runInContext(fn(n,maintenanceSource),page);
    page.loadInfo('updates');
    assert(page.pageFor('updates').rows.every(r=>r.readOnly));
    const stale=reply;
    reply(null);
    const retry=page.pageFor('updates').rows[0];
    assert.equal(retry.label,'Try Again');
    retry.act();
    reply({automatic:true,beta:false});
    stale({automatic:false,beta:true});
    const rows=page.pageFor('updates').rows;
    assert.equal(rows[1].value,'On');
    assert.equal(rows[2].value,'Off');
    assert(!rows[2].readOnly);
}
{
    let restricted=true, active=false;
    const host={currentSettingsPage:'maintenance',supports:()=>true,onOff:c.onOff,
        access:{blocked:rule=>restricted && rule==='launcher'},
        fileSharing(params,reply){
            if('enabled' in params)active=params.enabled;
            reply(active?{url:'http://example.test',code:'123456',remaining:60}:{});
        }};
    const page=vm.createContext({host,demo:true,Ui:{text:(s,v)=>s.replace('%1',v)},
        chooserSelected:false,sharing:{},sharingUnlocked:false,sharingRequest:0,changingSharing:false,
        sharingExpiry:{start(){},stop(){}},job:'',refresh(){}});
    for(const n of ['maintenance','readSharing','selectSharing','lockSharing']) vm.runInContext(fn(n,maintenanceSource),page);
    const row=()=>page.maintenance().rows[0];
    assert.equal(page.maintenance().rows.find(r=>r.label==='Export Settings').restriction,'launcher');
    assert.equal(row().restriction,'launcher');
    row().act();
    assert(active && row().note.includes('123456'));
    page.lockSharing();
    assert(!row().note.includes('123456') && !row().note.includes('http') && row().restriction==='launcher');
    row().act();
    assert(active && row().note.includes('123456') && !row().restriction);
    row().act();
    assert(!active && !page.sharingUnlocked);
    restricted=false;
    row().act();
    page.lockSharing();
    assert(row().note.includes('123456'));
    row().act();
    assert(!active);
}
let notice, noticeTitle;
c.maintenance=vm.createContext({host:c,Ui:c.Ui,installedDemoVersion:'',demo:true,projectUrl:'github.com/myhades/tvos-suite',dialog:{alert:(title,body)=>{noticeTitle=title;notice=body;}}});
for(const n of ['pageFor','about','build','version','releaseLabel','info','size','showProject','showHelp','resetOptions']) vm.runInContext(fn(n,maintenanceSource),c.maintenance);
{
    const actions=[],jobs=[];
    const page=vm.createContext({host:{currentSettingsPage:'updates',version:'0.1.0',previewBuild:'abc',onOff:()=>''},
        Ui:{text:(s,v)=>s.replace('%1',v)},dialog:{presentActions:(...args)=>actions.push(args)},
        installedDemoVersion:'',automatic:false,beta:false,savingBeta:false,demo:true,job:'',lastCheck:0,run:id=>jobs.push(id)});
    for(const n of ['updates','toggleBeta','versionNote','checkNote','version','build','releaseLabel','checkedRelease'])
        vm.runInContext(fn(n,maintenanceSource),page);
    const id='d6095449e8-e085ca388025';
    assert.equal(page.releaseLabel('0.2.1',id,'beta.1'),'0.2.1 Beta 1 (d609544)');
    assert.equal(page.releaseLabel('0.2.1',id,'rc.2'),'0.2.1 RC 2 (d609544)');
    assert.equal(page.releaseLabel('0.2.1',id),'0.2.1 (d609544)');
    const updateSource=fs.readFileSync(require('path').join(__dirname,'../../app/settings/SoftwareUpdate.qml'),'utf8');
    page.refresh=()=>{};
    page.software=vm.createContext({pages:page,dialog:page.dialog,Ui:page.Ui,host:page.host,
        ready:null,downloading:false,atHome:false,confirmCancel:false,progress:25,cancelling:false});
    for (const n of ['row','confirmCancellation','cancelTransfer','start','finish','showReady','install'])
        vm.runInContext(fn(n,updateSource),page.software);
    page.software.downloading=true;
    page.software.update=page.software;
    const loading=page.updates().rows[0];
    assert.equal(loading.label,'Update Software');
    assert(loading.busy && !loading.readOnly);
    const beta=page.updates().rows[2];
    assert.equal(beta.label,'Beta Updates');
    assert(!beta.readOnly && !beta.arrow);
    beta.act();
    assert(page.beta && page.software.downloading && !page.automatic);
    page.software.downloading=false;
    const first=page.updates().rows[0];
    assert.equal(first.label,'Update Software');
    assert(first.note.endsWith('Last check: Never'));
    first.act();
    assert.deepEqual(jobs,['check']);
    page.checkedRelease({version:'0.2.0',build:'def',lastCheck:123});
    assert.equal(page.lastCheck,123);
    assert(actions[0][1].includes('0.2.0 (def)'));
    assert.equal(actions[0][2][0].label,'Download and Install');
    assert.equal(actions[0][3].dismissLabel,'Update Later');
    assert(actions[0][3].focusFirst);
    assert.deepEqual(jobs,['check']);
    actions[0][2][0].act();
    assert.deepEqual(jobs,['check','update']);
    page.checkedRelease({version:'0.2.0',build:'def',lastCheck:123,queued:true});
    assert.deepEqual(actions[1][2].map(b=>b.label),['Update Automatically','Update Now']);
    assert.equal(actions[1][3].dismissLabel,'Update Later');
    assert(actions[1][3].focusFirst);
    page.checkedRelease({version:'0.2.0',build:'def',lastCheck:123,queued:true,automatic:true});
    assert.deepEqual(actions[2][2].map(b=>b.label),['Update Now']);
    assert(actions[2][3].focusFirst);
    assert(!actions[2][1].includes('Update Automatically'));
    page.host.currentSettingsPage='system';
    page.checkedRelease({version:'0.2.0',build:'def',lastCheck:456});
    assert.equal(actions.length,3);
}

{
    const prompts=[], jobs=[], alerts=[];
    let onActive;
    const flow=vm.createContext({Ui:c.Ui,job:'',refresh(){},host:{backupPassword:(submit,confirm)=>prompts.push({submit,confirm})},
        dialog:{active:true,notices:[],activeChanged:{connect:f=>onActive=f,disconnect:()=>onActive=null},
                alert:title=>alerts.push(title)},execute:(action,data)=>jobs.push([action,data.password,data.file])});
    vm.runInContext(fn('password',maintenanceSource),flow);
    flow.password('export');
    assert.equal(flow.job,'export-password');
    prompts.shift().submit('a ');
    assert.equal(flow.job,'export-password');
    assert.equal(prompts[0].confirm,true);
    assert.equal(jobs.length,0);
    prompts.shift().submit('a');
    assert.equal(alerts.length,1);
    assert.equal(prompts.length,0);
    assert.equal(jobs.length,0);
    flow.password('export');
    assert.equal(prompts.length,0);
    assert.equal(flow.job,'export-password');
    flow.dialog.active=false;
    onActive();
    assert.equal(flow.job,'');
    flow.password('export');
    prompts.shift().submit(null);
    assert.equal(flow.job,'');
    flow.password('export');
    prompts.shift().submit('');
    prompts.shift().submit(null);
    assert.equal(flow.job,'');
    flow.password('export');
    prompts.shift().submit('');
    prompts.shift().submit('');
    flow.password('import','blank');
    prompts.shift().submit('');
    flow.password('export');
    prompts.shift().submit('b');
    prompts.shift().submit('b');
    flow.password('import','file');
    prompts.shift().submit('c');
    assert.deepEqual(jobs,[['export','',undefined],['import','','blank'],['export','b',undefined],['import','c','file']]);
    assert.equal(prompts.length,0);
}
const about=c.pageFor('about').rows;
assert.deepEqual(Array.from(about,r=>r.label),['Project','Version','Build','Name','Model','webOS','Available']);
assert.equal(about[0].group,'tvOS Suite');
assert.equal(about[3].group,'Device');
assert(about.slice(1).every(r=>r.readOnly && r.plain));
assert.equal(about[1].value,'2.1');
assert(about[0].disclosure && !about[0].note);
about[0].act();
assert.equal(noticeTitle,'Project');
assert(notice.includes('github.com/myhades/tvos-suite'));
assert(!c.pageFor('legal').rows.some(r=>r.label==='GitHub'));
vm.runInContext(fn('systemPage'),c);
vm.runInContext(fn('airPlayHomePage'),c);
vm.runInContext(fn('speakerRow',maintenanceSource),c.maintenance);
c.maintenance.installed=false;
c.companionSettings={enabled:false};c.companionCameras=[];c.companionScenes=[];
const homeRows=()=>c.pageFor('airplay-home').rows;
const disabledRows=homeRows();
assert.deepEqual(Array.from(disabledRows.filter(r=>!r.hidden),r=>r.group),['Optional Components','Home']);
assert.equal(homeRows()[0].page,'speaker-component');
for(const [paired,connected,status] of [[false,false,'Not Paired'],[true,false,'Not Connected'],[true,true,'Connected']]){
    c.companionSettings={enabled:true,paired,connected};
    assert.deepEqual(Array.from(homeRows(),r=>r.label),Array.from(disabledRows,r=>r.label));
    assert(!homeRows()[2].hidden);
    assert.equal(homeRows()[3].hidden,!paired);
    assert.equal(homeRows()[2].value,status);
    assert.deepEqual(Array.from(homeRows().slice(2),r=>r.label),['Status','Cameras and Scenes','Unpair']);
    assert.equal(homeRows().at(-1).hidden,!paired);
}
c.companionSettings={enabled:true,paired:true,connected:true};
assert.equal(general[general.findIndex(r=>r.label==='Legal')-1].page,'privacy');
const device=general.slice(-3);
assert.deepEqual(Array.from(device,r=>r.label),['Open System Settings','Open System Home Screen','Restart Device']);
assert.equal(device[0].group,'Device');
assert.equal(device[0].act,c.openTvSettings);assert.equal(device[1].act,c.openSystemHome);
const privacyRows=c.pageFor('privacy').rows;
assert.deepEqual(Array.from(privacyRows,r=>r.label),['Reduce Tracking','Share tvOS Suite Analytics','Analytics Logs','About Analytics & Privacy']);
assert(privacyRows[0].note && privacyRows.slice(1).every(row=>!row.note));
assert.equal(privacyRows[1].group,'Analytics');
assert.equal(privacyRows[1].page,'analytics');
assert.equal(privacyRows[2].page,'analyticsLogs');
c.analyticsLogs={directory:'/logs',files:['2026-12-01.jsonl'],sizes:{'2026-12-01.jsonl':1600}};
assert.equal(c.pageFor('privacy').rows[2].note,'/logs');
let selectedFile;
c.askDeleteLog=f=>{selectedFile=f;};
const logs=c.pageFor('analyticsLogs');
assert(!logs.directory && logs.rows[0].destructive);
logs.rows[0].act();
assert.strictEqual(selectedFile,'');
assert.equal(logs.rows[1].group,'Files');
assert(logs.rows[1].storageAction);
assert.equal(logs.rows[1].value,'1.6 KB');
logs.rows[1].act();
assert.equal(selectedFile,c.analyticsLogs.files[0]);
c.analyticsLogs.files=[];
assert(c.pageFor('analyticsLogs').rows[0].readOnly);
assert.deepEqual(Array.from(c.pageFor('system').rows.filter(r=>!r.hidden),r=>r.label),['Help','Software Updates','Reset','Restart','Manage Launcher']);
c.previewReturn=()=>{};
c.privacySaving=true;
const previewSystem=c.pageFor('system').rows.filter(r=>!r.hidden);
assert.deepEqual(Array.from(previewSystem,r=>r.label),['Help','Software Updates','Reset','Restart','Manage Launcher']);
assert.equal(previewSystem[0].group,'Info');
assert.equal(previewSystem[1].group,'Maintenance');
assert.equal(previewSystem.at(-1).group,'Administration');
assert.equal(previewSystem[2].act,c.maintenance.resetOptions);
previewSystem[0].act();
assert.equal(noticeTitle,'Help');
assert(notice.includes('github.com/myhades/tvos-suite'));
let requestedOperation;
c.maintenance.beginOperation=action=>requestedOperation=action;
previewSystem[3].act();
assert.equal(requestedOperation,'restart-launcher');
assert(!device[2].disclosure && !device[2].page);
const calls=[];
const controllerSource=fs.readFileSync(require('path').join(__dirname,'../../app/settings/MaintenanceController.qml'),'utf8');
const restartCtx={restartingDevice:false,onTv:true,previewReturn:()=>{},deviceRestartTimeout:{start(){}},refreshSettings(){},
    appId:'tv',call:(uri,request)=>calls.push(request.settings.powerRequest)};
restartCtx.companionSettings={systemHome:false};
restartCtx.deviceCommand=vm.runInNewContext('('+fn('deviceCommand',controllerSource)+')',restartCtx);
const reboot=vm.runInNewContext('('+fn('restartDevice',controllerSource)+')',restartCtx);
reboot();assert.equal(calls.length,0);
restartCtx.previewReturn=null;restartCtx.restartingDevice=false;reboot();reboot();assert.equal(calls.length,1);
assert.match(calls[0],/^reboot:[0-9]{13}$/);
restartCtx.companionSettings.systemHome=true;
restartCtx.maintenanceRequest=action=>calls.push(action);
restartCtx.restartingDevice=false;reboot();
assert.deepEqual(calls.slice(1),['restart-device']);
const privacy=c.pageFor('privacy').rows.find(r=>r.label==='Reduce Tracking');
assert(privacy.busy && !privacy.value);
c.privacySaving=false;
c.previewReturn=null;
c.onTv=false;
assert.deepEqual(Array.from(pages('top')),['preferences','accounts','av','saver','airplay-home','remote','ax:main','apps']);
assert(pages('preferences').includes('about'));
const desktopRows=c.pageFor('apps').rows.slice(1);
assert.equal(desktopRows[0].group,'Icon Sources');assert.equal(desktopRows[0].label,'App Store');
c.onTv=true;
const appRows=c.pageFor('apps').rows.slice(1), resources=appRows.slice(0,3);
assert.deepEqual(Array.from(resources,r=>r.label),['Update Icon Resources','App Store','Built-in']);
assert.deepEqual(Array.from(appRows.slice(3),r=>r.label),['TMDB','More System Apps']);
assert.equal(appRows[3].group,'Top Shelf');
{
    const previous=c.dialog, alerts=[];
    c.Ui.text=(key,name)=>c.Messages.format('en',key,name);
    c.dialog={alert:(title,body)=>alerts.push([title,body])};
    const tmdbRow=()=>c.pageFor('apps').rows.find(row=>row.label==='TMDB');
    for(const state of ['missing','invalid','offline']){
        c.tmdbState=state;
        const row=tmdbRow();
        assert(row.disclosure);
        assert.equal(row.value,state==='missing'?'Set Up':'Review');
        row.act();
        assert.equal(alerts.length,1);
        assert.equal(alerts.pop()[1].includes('config/tmdb.key'),state!=='offline');
    }
    c.tmdbState='checking';
    assert(tmdbRow().busy && tmdbRow().readOnly);
    c.tmdbState='ready';
    assert(!tmdbRow().disclosure && tmdbRow().value==='On');
    c.dialog=previous;
    c.Ui.text=englishText;
}
assert(!appRows.some(row=>row.label==='Swipe Up Hint'));
const emptySystem=c.pageFor('lg-apps').rows;
assert.equal(emptySystem.length,1);
assert.equal(emptySystem[0].label,'No Apps Available');
assert(emptySystem[0].plain && emptySystem[0].readOnly);
c.updateApps=()=>{};
resources[1].act();resources[2].act();
assert.equal(c.prefs.storeIcons,false);assert.equal(c.prefs.layeredArtwork,false);
c.fetchingPack=false; c.previewReturn=()=>{};
resources[0].act();c.previewReturn=null;
assert(c.pageFor('apps').rows[1].busy && c.pageFor('apps').rows[1].readOnly);
c.iconRefresh.busy=false;
c.Cat.SETTINGS_ID='tvos-suite.settings';
c.candidates=[{id:c.Cat.SETTINGS_ID,name:'Settings'},
    {id:'z',name:'Zed'}, {id:'b',name:'白色'}, {id:'hidden',name:'AAA'},
    {id:'s2',name:'香港',systemEntry:true}, {id:'s1',name:'爱奇艺',systemEntry:true},
    {id:'s3',name:'Audio',systemEntry:true}, {id:'a',name:'Äpp'}
];
c.storeState=()=>({hidden:['hidden','s1']});
const listed=id=>Array.from(c.pageFor(id).rows.filter(row=>row.appArtwork));
assert.deepEqual(listed('apps').map(r=>r.appArtwork.id),['a','b','z','hidden']);
assert.deepEqual(listed('lg-apps').map(r=>r.appArtwork.id),['s3','s2','s1']);
assert.deepEqual(listed('apps').map(r=>r.value),['Shown','Shown','Shown','Hidden']);
assert([...listed('apps'),...listed('lg-apps')].every(row=>!row.hidden));
assert.deepEqual(listed('lg-apps').map(r=>r.value),['Shown','Shown','Hidden']);
assert([...listed('apps'),...listed('lg-apps'),c.pageFor('apps').rows.at(-1)].every(r=>!r.note));
vm.runInContext(fn('appPage'),c);
c.runningIds=[];c.deletable=()=>true;
c.installed={a:{vendor:'My Company',version:'1.2.0',appsize:11131016}};
const detail=c.pageFor('app:a').rows;
assert.deepEqual(Array.from(detail,r=>r.label),['Visibility','Delete App','Icon Source','Top Shelf','Version','Vendor','App ID','App Size']);
assert(detail[1].destructive);
assert.deepEqual(Array.from(detail.slice(4),r=>r.value),['1.2.0','My Company','a','11.1 MB']);
assert.equal(c.pageFor('app:s1').rows.at(-1).label,'App ID');
assert.equal(detail[0].value,'Shown');assert.equal(typeof detail[0].act,'function');
assert(!detail[0].note && !detail[2].note && detail[2].readOnly && detail[2].plain && detail[2].group==='Info' && !detail[2].act && !detail[2].page);
assert.equal(c.Messages.format('zh-Hans',detail[1].note,'Äpp'),'从这台电视上删除“Äpp”及其数据。');
c.runningIds=['a'];
const quitIds=[];
c.quitApp=app=>quitIds.push(app.id);
c.pageFor('app:a').rows.find(row=>row.label==='Quit App').act();
assert.deepEqual(quitIds,['a']);
c.runningIds=[];
c.candidates=[];
c.settings.open=true;
c.startVisualEdit();assert(c.visualEdit&&!c.settings.open&&!c.editing);
function key(k){c.okSuppress=false;c.keyDown(k,false)}
key(2);assert.equal(c.selected,1);key(5);assert(c.editing);key(1);assert.equal(c.apps[0].id,'b');assert.equal(c.apps[c.shelfApp].id,'a');assert.equal(c.revealTimer.index,c.shelfApp);key(5);assert(!c.editing&&c.visualEdit);
key(2);key(2);key(5);assert(c.editing);key(1);key(5);assert.equal(c.saved,'b,c,a,hdmi');assert(c.visualEdit);
key(6);assert(!c.visualEdit&&!c.editing);
c.startVisualEdit();key(5);key(6);assert(!c.visualEdit&&!c.editing);
assert(!s.includes('editButtonFocused'));assert(!s.includes('toggleVisualEdit'));
// Pick up a grid app over a different Dock backdrop. Navigating back to the Dock must keep that scene.
Object.assign(c, {
    apps: [{id:'movie'}, {id:'player'}], cols:1, selected:1, shelfApp:0, mode:'grid',
    shownScene:{appId:'movie', key:'movie|poster-2'}, rev:0, returningToDock:false, styleOf:()=>'none',
    row:i=>Math.floor(i/c.cols), scheduleCarousel(){}, backdrop:{discardPending(){}, show(scene){ c.shownScene=scene; }}
});
Object.defineProperty(c,'grid',{get(){return this.mode==='grid';}});
vm.runInContext(fn('render'),c);
c.startEditing();
assert.equal(c.shownScene.key,'movie|poster-2');
c.render(true);
assert.equal(c.shownScene.key,'movie|poster-2');
c.editKey(Qt.Key_Up,false);
assert(c.editing);
assert.equal(c.shownScene.appId,'player');
c.finishEditing();
assert(!c.grid);
c.shownScene={appId:'player',key:'player|poster-3',style:'carousel'};
c.startEditing();
c.sceneFor=()=>({appId:'movie',key:'unexpected replacement'});
c.render(true);
assert.equal(c.shownScene.key,'player|poster-3');
assert.equal(c.style,'carousel');
console.log('PASS: pickup retains the visible poster and crossing into the Dock adopts the grabbed app');
console.log('PASS: Settings structure, region ordering, app selection, two consecutive moves, saving, Back while selecting/moving, removed permanent button');

// A release arms the timer. Only the quiet-gap handler may activate the selected row.
let restarts = 0;
const release = vm.runInNewContext('(' + fn('keyUp') + ')', {
    operationLocked:false, heldDirection:0,
    isOk: key => key === Qt.Key_Return, okSuppress: true, settings: { open: true },
    okGap: { restart() { restarts++; } },
    settingsView: { releaseRow() { assert.fail('Settings activated before the release gap elapsed'); } }
});
release(Qt.Key_Return, true);
release(Qt.Key_Return, false);
assert.equal(restarts, 2);

// Changing the locale refreshes the settings model synchronously, while the picker is still open.
for (const n of ['settingsKey','activateRow','refreshSettings']) vm.runInContext(fn(n),c);
c.settingsView = {
    currentPanel: {scrollDestination: 0, audioSlider:{consume:()=>false, focused:false, enter(){}}},
    present(id,model,index,dir,savedOffset) { Object.assign(this,{id,page:model,index,savedOffset}); },
    selectRow(index) { this.index = index; }
};
c.applyLocale = () => {
    c.Ui.language = c.Messages.resolve(c.prefs.uiLanguage,c.tvLanguage);
    c.refreshSettings();
};
c.settings.stack = [{page:'preferences',index:5}];
c.prefs.uiLanguage = 'en';
c.applyLocale();
c.settingsView.currentPanel.scrollDestination = 46;
const ok = () => c.settingsKey(Qt.Key_Return,false);
ok();
const labels = () => Array.from(c.settingsView.page.rows,row => row.label);
const before = labels();
const german = before.indexOf('Deutsch');
c.settingsKey(Qt.Key_Down,false);
assert.equal(c.settingsView.index,german);
ok();
assert.equal(c.settingsView.id,'choice:preferences:5');
assert.equal(c.settingsView.index,german);
assert.deepEqual(labels(),before);
assert.deepEqual(Array.from(c.settingsView.page.rows,row => row.checked),before.map((_,i) => i === german));
c.settingsKey(Qt.Key_Back,true);
assert.equal(c.settingsView.id,'preferences');
assert.equal(c.settingsView.savedOffset,46);
assert.equal(c.settingsView.index,5);
ok();
assert.equal(c.settingsView.index,1);
assert.equal(labels()[1],'Deutsch');

// Only the first actionable press during a page transition survives, in either direction.
c.settingsView.transitioning=true;
const pickerId=c.settingsView.id;
for(const [first,second] of [[Qt.Key_Return,Qt.Key_Back],[Qt.Key_Back,Qt.Key_Return]]) {
    c.settingsView.pendingKey=0;
    for(const key of [Qt.Key_Left,first,first,second]) c.settingsKey(key,key===Qt.Key_Back);
    assert.equal(c.settingsView.pendingKey,first);
    assert.equal(c.settingsView.id,pickerId);
}
