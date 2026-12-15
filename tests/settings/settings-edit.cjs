const fs=require('fs'),vm=require('vm'),assert=require('assert');
const pagesSource=fs.readFileSync(require('path').join(__dirname, '../../app/settings/SettingsPages.qml'),'utf8');
const s=pagesSource+'\n'+fs.readFileSync(require('path').join(__dirname, '../../app/home/Home.qml'),'utf8');
function fn(n){let a=s.indexOf('function '+n+'('),b=s.indexOf('{',a),d=1,i=b+1;for(;d;i++){if(s[i]==='{')d++;if(s[i]==='}')d--;}return s.slice(a,i);}
const Qt={Key_Left:1,Key_Right:2,Key_Up:3,Key_Down:4,Key_Return:5,Key_Back:6};
const c={Qt,Ui:{text:s=>s,appName:a=>a.name},confirmDialog:{blocking:false},touchEditTimer(){},restoringMenuFocus:false,folderGrid:{blocking:false},shelfApp:0,shelfTimer:{stop(){}},revealTimer:{running:true,index:0},armReveal(){},apps:[{id:'a'},{id:'b'},{id:'c'},{id:'hdmi',fixed:true}],selected:0,cols:6,editing:false,visualEdit:false,settings:{open:true},appMenu:{shown:false},Cat:{movable:a=>a&&!a.fixed},closeSettings(){c.settings.open=false},pressTimer:{stop(){}},holdTimer:{stop(){}},setMode(m){c.mode=m},render(){},tileAt:()=>null,bumpTile(){},appModel:{move(){}},saveOrder(){c.saved=c.apps.map(a=>a.id).join(',')},row:i=>Math.floor(i/6),move(dx,dy){c.selected=Math.max(0,Math.min(c.apps.length-1,c.selected+dx+dy*6))},isBack:k=>k===6,isOk:k=>k===5,okSuppress:false,okGap:{running:false,stop(){}},lastMove:0};
c.host=c;
c.settingsPages=c;
Object.defineProperties(c, {
    clockDisplay:{get(){return c.clock;}},
    view:{get(){return c.settingsView;}},
    hint:{get(){return c.shelfHint;}},
    refreshTask:{get(){return c.iconRefresh;}}
});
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
Object.assign(c,{prefs:{},initial:'',version:'2.1',asHome:false,tmdbNotice:'',openTvSettings(){},openSystemHome(){}});
function qmlLibrary(file, imports={}) {
    const context=vm.createContext(imports);
    vm.runInContext(fs.readFileSync(require('path').join(__dirname,'../../app',file),'utf8').replace('.pragma library','').replace(/^\.import .*$/gm,''),context);
    return context;
}
c.Messages=qmlLibrary('data/Messages.js');c.Regions=qmlLibrary('data/Regions.js');
const {inputIcon,inputIcons}=qmlLibrary('data/Catalog.js');
Object.assign(c.Cat,{inputIcon,inputIcons});
c.AppNameOrder=qmlLibrary('data/AppNameOrder.js',{Pinyin:qmlLibrary('data/PinyinData.js')});
c.storeState=()=>({hidden:[]});c.Cat.isHidden=(id,state)=>state.hidden.includes(id);
for(const n of ['settingsAppRows','visibilityLabel','sourceVisibilityLabel']) vm.runInContext(fn(n),c);
c.Locale=qmlLibrary('data/Locale.js',{Regions:c.Regions,Messages:c.Messages});
c.tvRegion='DE';c.applyLocale=()=>{};c.tmdbKey='';c.shelfHint={full:false};
for(const n of ['regionLabel','localeOptions']) vm.runInContext(fn(n),c);
c.Ui.language='de';c.prefs.uiLanguage='de';c.tvLanguage='en';
c.Ui.languageName=tag=>({de:'Deutsch',en:'English',auto:'Sprache des Fernsehers'})[tag]||tag;
c.Ui.localizedLanguageName=tag=>c.Messages.format(c.Ui.language,({de:'German',en:'English'})[tag]||tag);
c.tvTimeFormat='HH24';c.clock={update(){}};c.onOff=v=>v?'On':'Off';
vm.runInContext(fn('choicePage'),c);
const pages=id=>c.pageFor(id).rows.map(r=>r.page);
assert.deepEqual(Array.from(pages('top')),['preferences','accounts','av','saver','sources','remote','apps','network','system']);
assert(c.pageFor('top').rows.every(r=>!r.note));
assert.deepEqual(Array.from(c.pageFor('accounts').rows,r=>[r.group,r.label,!!(r.page||r.act||r.choices||r.input)]),
    [['Default','Add Default Profile',false],['Other','Add New Profile',false]]);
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
c.deviceStatus.outputPending=()=>false;
c.deviceStatus.pickerRoutes=[c.deviceStatus.outputs[0],...c.deviceStatus.speakers];
c.deviceStatus.outputChecked=id=>id===c.deviceStatus.activeOutput;
assert.equal(output.value(),'tv');
const outputRows=()=>c.pageFor(output.page).rows;
assert(outputRows()[0].checked);
assert(outputRows()[3].hidden);
outputRows()[2].act();
assert(outputRows()[2].checked && !outputRows()[3].hidden);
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
assert.deepEqual(Array.from(pages('preferences').filter(Boolean)),['about']);
const general=c.pageFor('preferences').rows;
const appearance = general[1];
assert.deepEqual(Array.from(appearance.choices), ['Automatic', 'Light', 'Dark']);
assert.equal(appearance.current, 'Automatic');
appearance.choose('Light');
assert.equal(c.pageFor('preferences').rows[1].value, 'Light');
const settingsApp=general.find(row=>row.label==='Settings App');
assert.equal(settingsApp.group,'Home Screen');
assert.equal(settingsApp.note,'Choose what the Settings app opens.');
const holdHint='Press and hold the Settings app to open Launcher Settings.';
assert.deepEqual(Array.from(c.choicePage(settingsApp).rows, row=>row.note),[holdHint,holdHint,'']);
assert(!general.some(r=>r.label==='Profile Initial'));
assert.equal(general[1].note,'Change the appearance of backgrounds and menus.');
assert.equal(general[2].group,'Language & Region');assert.equal(general[2].label,'Language');assert.equal(general[3].label,'Region');
const market=general[3];assert.deepEqual(Array.from(market.choices.slice(0,2)),['auto','DE']);
assert.equal(c.choicePage(market).twoLineRows,false);market.choose('HK');
assert.equal(c.pageFor('preferences').rows[3].value,'Hongkong');
const clockRow=()=>c.pageFor('preferences').rows[4];
assert.equal(clockRow().label,'Time Format');
assert(!clockRow().choices);assert.equal(clockRow().value,'24-Hour');
clockRow().act();assert.equal(c.prefs.clockMode,'12');assert.equal(clockRow().value,'12-Hour');
clockRow().act();assert.equal(c.prefs.clockMode,'24');assert.equal(clockRow().value,'24-Hour');
const picker=c.choicePage(general[2]), options=picker.rows;
assert(picker.twoLineRows);
assert.deepEqual(Array.from(options.slice(0,3),r=>[r.label,r.detail,r.checked]),[
    ['Sprache des Fernsehers','Englisch',false],['Deutsch','',true],['English','Englisch',false]
]);
assert.equal(options.filter(r=>r.checked).length,1);
options[2].pick();assert.equal(c.prefs.uiLanguage,'en');
options[0].pick();assert.equal(c.prefs.uiLanguage,'auto');
c.Ui.language='en';
const following=c.choicePage(c.pageFor('preferences').rows[2]).rows;
assert(following[0].checked);assert.equal(following[1].label,'English');assert(!following[1].checked);
c.sources=[{id:'hdmi',label:'HDMI 1'}];c.sourcePref=()=>({name:'Console'});
c.changeSource=(id,key,value)=>{c.sourceChange=[id,key,value];};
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
assert.equal(c.pageFor('sources').rows[0].note,'“Console”未连接。');
for(const [mode,label] of [['Automatic','自动'],['On','显示'],['Off','隐藏']]){
    c.sourcePref=()=>({mode});
    const row=c.pageFor('source:hdmi').rows[0];
    assert.equal(c.pageFor('sources').rows[0].value,label);assert.equal(row.value,label);
    assert.equal(c.choicePage(row).rows.find(option=>option.checked).label,label);
}
c.sources[0].connected=true;c.sourcePref=()=>({});
assert.equal(c.pageFor('sources').rows[0].note,'“HDMI 1”已连接。');
c.Ui.text=englishText;
assert.equal(c.pageFor('about').rows[0].value,'2.1');
vm.runInContext(fn('systemPage'),c);
vm.runInContext(fn('companionSettingsPage'),c);
for(const [paired,connected,outer,inner] of [[false,false,'Not Paired','Not Paired'],[true,false,'Paired','Not Connected'],[true,true,'Paired','Connected']]){
    c.companionSettings={enabled:true,paired,connected};c.companionCameras=[];c.companionScenes=[];
    assert.equal(c.pageFor('system').rows[1].value,outer);
    assert.equal(c.pageFor('companion-settings').rows[0].value,inner);
}
c.companionSettings={enabled:true,paired:true,connected:true};
for(const asHome of [false,true]){
    c.asHome=asHome;
    const system=c.pageFor('system').rows.slice(2);
    assert.deepEqual(Array.from(system,r=>r.label),['Reduce Tracking','Open System Settings','Open System Home','Reload Launcher']);
    assert.equal(system[3].group,'Launcher');assert.equal(system[3].act,c.reloadLauncher);
    assert.equal(system[0].group,'Device');assert(system[0].note);
    assert.equal(system[1].act,c.openTvSettings);assert.equal(system[2].act,c.openSystemHome);
    assert(!system[2].note);
}
c.onTv=false;
assert.deepEqual(Array.from(pages('top')),['preferences','accounts','av','saver','remote','apps']);
assert(pages('preferences').includes('about'));
const desktopRows=c.pageFor('apps').rows;
assert.equal(desktopRows[0].group,'Icon Sources');assert.equal(desktopRows[0].label,'App Store');
c.onTv=true;
const appRows=c.pageFor('apps').rows, resources=appRows.slice(0,3);
assert.deepEqual(Array.from(resources,r=>r.label),['Update Icon Resources','App Store','Built-in']);
assert.deepEqual(Array.from(appRows.slice(3),r=>r.label),['External Media Information','Swipe Up Hint','Cache Expiration']);
assert.deepEqual(Array.from(appRows[5].choices,appRows[5].format),['2 Hours','1 Day','3 Days','7 Days','30 Days']);
appRows[5].choose(720);
assert.equal(c.prefs.shelfCacheHours,720);
assert.equal(appRows[3].group,'Top Shelf');
assert(!appRows[3].note);
c.updateApps=()=>{};
resources[1].act();resources[2].act();
assert.equal(c.prefs.storeIcons,false);assert.equal(c.prefs.layeredArtwork,false);
resources[0].act();
assert(c.pageFor('apps').rows[0].busy && c.pageFor('apps').rows[0].readOnly);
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
assert.deepEqual(listed('lg-apps').map(r=>r.value),['Shown','Shown','Hidden']);
assert([...listed('apps'),...listed('lg-apps'),c.pageFor('apps').rows.at(-1)].every(r=>!r.note));
vm.runInContext(fn('appPage'),c);
c.runningIds=[];c.deletable=()=>true;
const detail=c.pageFor('app:a').rows;
assert.deepEqual(Array.from(detail,r=>r.label),['Visibility','Delete App','Icon Source','Top Shelf']);
assert.equal(detail[0].value,'Shown');assert.equal(typeof detail[0].act,'function');
assert(!detail[0].note && !detail[2].note && detail[2].readOnly && detail[2].plain && detail[2].group==='Resources' && !detail[2].act && !detail[2].page);
assert.equal(c.Messages.format('zh-Hans',detail[1].note,'Äpp'),'从电视上删除“Äpp”及其数据。');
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
    isOk: key => key === Qt.Key_Return, okSuppress: true, settings: { open: true },
    okGap: { restart() { restarts++; } },
    settingsView: { releaseRow() { assert.fail('Settings activated before the release gap elapsed'); } }
});
release(Qt.Key_Return, true);
release(Qt.Key_Return, false);
assert.equal(restarts, 2);

// Changing the locale refreshes the settings model synchronously, while the picker is still open.
for (const n of ['settingsKey','refreshSettings']) vm.runInContext(fn(n),c);
c.settingsView = {
    currentPanel: {scrollDestination: 0},
    present(id,model,index,dir,savedOffset) { Object.assign(this,{id,page:model,index,savedOffset}); },
    selectRow(index) { this.index = index; }
};
c.applyLocale = () => {
    c.Ui.language = c.Messages.resolve(c.prefs.uiLanguage,c.tvLanguage);
    c.refreshSettings();
};
c.settings.stack = [{page:'preferences',index:2}];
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
assert.equal(c.settingsView.id,'choice:preferences:2');
assert.equal(c.settingsView.index,german);
assert.deepEqual(labels(),before);
assert.deepEqual(Array.from(c.settingsView.page.rows,row => row.checked),before.map((_,i) => i === german));
c.settingsKey(Qt.Key_Back,true);
assert.equal(c.settingsView.id,'preferences');
assert.equal(c.settingsView.savedOffset,46);
assert.equal(c.settingsView.index,2);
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
