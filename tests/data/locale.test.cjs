const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const read=n=>fs.readFileSync(path.join(__dirname,'../../app',n),'utf8').replace(/^\.pragma library\s*/,'');
const regions=vm.runInNewContext(read('data/Regions.js')+';this');
const messages=vm.runInNewContext(read('data/Messages.js')+';this');
const locale={Regions:regions,Messages:messages};vm.createContext(locale);vm.runInContext(read('data/Locale.js').replace(/^\.import .*$/gm,''),locale);
assert.equal(locale.options({},'DE','de-DE').region,'DE');
assert.equal(locale.options({tmdbRegion:'US',tmdbLanguage:'en-US'},'DE','de-DE').language,'de-DE');
assert.equal(locale.options({tmdbRegion:'auto',tmdbLanguage:'auto'},'AUT','fr_FR').region,'AT');
assert.equal(locale.language('fr_FR'),'fr-FR');assert.equal(regions.code('CHE'),'CH');
assert.equal(locale.language('zh-Hans'), 'zh-CN');
assert.equal(locale.language('zh_Hant_HK'), 'zh-HK');
assert.equal(locale.language('zh-Hant'), 'zh-TW');
assert.equal(locale.options({uiLanguage:'de'}, 'HK', 'zh-Hant-HK').language, 'de-DE');
assert.equal(regions.code('IND'),'IN');
assert.equal(regions.code('CHN'),'CN');assert.equal(regions.code('HKG'),'HK');
assert.equal(locale.options({uiLanguage:'zh-Hans',tmdbRegion:'HK'}, 'DE', 'de-DE').language,'zh-CN');
assert.equal(locale.options({uiLanguage:'zh-Hant',tmdbRegion:'HK'}, 'DE', 'de-DE').language,'zh-HK');
assert.equal(locale.options({tmdbLanguage:'fr-FR'}, 'DE', 'fr-FR').language,'fr-FR');
assert.equal(locale.options({uiLanguage:'en'}, 'US', 'en_GB').language,'en-GB');
for (const lang of ['en','de','zh-Hans','zh-Hant','es','fr','ja']) {
    const choices=Array.from(regions.choices('HK',lang));
    assert.deepEqual(choices.slice(0,2),['auto','HK']);assert.equal(new Set(choices).size,choices.length);
    const collator = new Intl.Collator(lang.startsWith('zh') ? lang + '-u-co-pinyin' : lang, {sensitivity:'base'});
    const alphabetical = Object.keys(regions.countries).filter(code => code !== 'HK').sort((a,b) =>
        collator.compare(regions.name(a,lang), regions.name(b,lang)) || a.localeCompare(b));
    assert.deepEqual(choices.slice(2), alphabetical);
    const setup=regions.setupChoices('HKG',lang);
    const picks=Array.from(regions.suggested[lang]);
    assert(picks.length>=1 && picks.length<=5);
    assert.deepEqual(Array.from(setup.entries.slice(0,setup.divider)),['HK', ...alphabetical.filter(x=>picks.includes(x))]);
    assert.deepEqual(Array.from(setup.entries.slice(setup.divider)),alphabetical.filter(x=>!picks.includes(x)));
    assert.equal(regions.setupChoices('',lang).divider,picks.length);
    for (const code of choices.slice(1)) assert(regions.name(code,lang).length>0 && regions.name(code,lang)!==code);
}
assert.equal(regions.name('DE','zh-Hans'),'德国');assert.equal(regions.name('DE','de'),'Deutschland');
assert.equal(locale.effectiveRegion({},'garbage'),'US');assert.equal(locale.language('bad value'),'en-US');
assert(locale.use12Hour({},'HH12'));assert(!locale.use12Hour({},'HH24'));
assert(!locale.use12Hour({clockMode:'24'},'HH12'));assert(locale.use12Hour({clockMode:'12'},'HH24'));
assert(locale.use12Hour({clockMode:'auto'},'HH12'));
assert(locale.use12Hour({tmdbRegion:'USA'},'HH24'));
assert(!locale.use12Hour({tmdbRegion:'CN'},'HH12'));
assert(!locale.use12Hour({tmdbRegion:'HK',clockMode:'24'},'HH12'));
assert.notEqual(locale.context({region:'DE',language:'de-DE'}),locale.context({region:'US',language:'de-DE'}));
const requests=[],queue=[];const c={console,XMLHttpRequest:function(){this.open=(_,url)=>{this.url=url};this.send=()=>{requests.push(this.url);queue.push(this)}}};
c.XMLHttpRequest.DONE=4;vm.createContext(c);vm.runInContext(read('data/Tmdb.js'),c);
let result;c.refresh('test-key',[{id:'netflix',tmdb:8,style:'carousel'}],r=>result=r,{region:'DE',language:'de-DE'});
assert(requests[0].includes('watch_region=DE'));assert(requests[0].includes('language=de-DE'));assert(!requests[0].includes('with_original_language'));
function reply(data){const r=queue.shift();r.readyState=4;r.status=200;r.responseText=JSON.stringify(data);r.onreadystatechange()}
reply({results:[{id:1,name:'Deutscher Titel',overview:'Beschreibung',backdrop_path:'/art.jpg'}]});
assert(requests[1].includes('de%2Cnull'));
assert(requests[1].includes('append_to_response=images'));
reply({backdrop_path:'/art.jpg',genres:[{name:'Drama'}],episode_run_time:[42],images:{logos:[{iso_639_1:'en',file_path:'/english.png'},{iso_639_1:'de',file_path:'/deutsch.png'}]}});
assert.equal(result.netflix[0].genre,'Drama');assert.equal(result.netflix[0].episodeMinutes,42);
assert.equal(result.netflix[0].name,'Deutscher Titel');assert(result.netflix[0].logo.endsWith('/deutsch.png'));
console.log('PASS: TV defaults, manual overrides, locale-specific cache identity, German TMDB requests and logo preference');
const home=require('../launcher-source.cjs');
function extract(name){const start=home.indexOf('function '+name+'('),open=home.indexOf('{',start);let d=1,end=open+1;for(;d;end++){if(home[end]==='{')d++;if(home[end]==='}')d--;}return home.slice(start,end)}
const callbacks=[],cached=[];const h={Locale:locale,prefs:{},tvRegion:'DE',tvLanguage:'de-DE',tmdbKey:'test',tmdbRequest:0,tmdbItems:{},rev:0,render(){},Store:{set(k,v){cached.push(v)},get(){return {context:'US|en-US|3',items:{old:[]},ts:Date.now()}}},Tmdb:{refresh(k,a,cb,o){callbacks.push(cb)},TTL:10000},Cat:{KNOWN:[],tmdbApps(){return []}},candidates:[]};
vm.createContext(h);for(const name of ['localeOptions','refreshTmdb','loadCache'])vm.runInContext(extract(name),h);
assert.equal(h.loadCache(),false);assert.equal(Object.keys(h.tmdbItems).length,0);
h.refreshTmdb();h.prefs={tmdbRegion:'US'};h.refreshTmdb();callbacks[0]({netflix:['stale']});assert.equal(cached.length,0);
callbacks[1]({netflix:['current']});assert.equal(cached.length,1);assert.equal(cached[0].context,'US|de-DE|10');
for (const count of [1, 4, 10]) assert.equal(locale.context(locale.options({posterNumber:count},'HK','zh-CN')), 'HK|zh-CN|10');
console.log('PASS: reject old US cache and ignore late replies from previous locale');

h.tmdbItems = {unavailable: ['cached'], empty: ['old'], netflix: ['old']};
// Only eligible discovery providers within their own retention window survive.
h.Cat.tmdbApps = () => ['unavailable','empty','netflix'].map(id => ({id}));
h.TopShelf = {usesDiscovery: () => true};
h.shelfOverrides = {};
h.shelfViews = {};
h.shelfLibrary = {feeds:{}, retentionFor:()=>86400000};
const savedAt = Date.now()-1000;
h.tmdbDates = {unavailable:savedAt, empty:savedAt-86400000, netflix:savedAt};
h.refreshTmdb();
callbacks.at(-1)({netflix: ['fresh']}, ['unavailable']);
assert.deepEqual(Array.from(h.tmdbItems.unavailable), ['cached']);
assert.equal(h.tmdbDates.unavailable, savedAt);
assert.deepEqual(Array.from(h.tmdbItems.netflix), ['fresh']);
assert.equal(h.tmdbItems.empty, undefined);

const sixPosters = Array.from({length: 6}, (_, i) => ({name: String(i)}));
const shelfCache = {context: 'HK|zh-CN|6', ts: Date.now(), items: {amazon: sixPosters}};
h.Store.get = () => shelfCache;
h.prefs = {tmdbRegion: 'HK', uiLanguage: 'zh-Hans', tmdbLanguage: 'en-US', posterNumber: 8};
assert.equal(h.loadCache(), false);
assert.equal(h.tmdbItems.amazon.length, 6);
h.prefs.posterNumber = 3;
assert.equal(h.loadCache(), false);
assert.equal(h.tmdbItems.amazon.length, 6);
shelfCache.context = 'HK|zh-CN|10';
assert.equal(h.loadCache(), true);
assert.equal(h.tmdbItems.amazon.length, 6);
h.prefs.uiLanguage = 'de';
h.tmdbItems = {};
assert.equal(h.loadCache(), false);
assert.equal(h.tmdbItems.amazon, undefined);

// Home clock formatting uses the same regional defaults.
const context = {Ui: {text: (key,t) => key.replace('%1',t)}, prefs: {}, Locale: locale, tvTimeFormat: 'HH24'};
vm.createContext(context); vm.runInContext(read('home/HomeLocale.js'), context);
for (const [h, m, expected24, expected12] of [[0,0,'00:00','12:00 AM'],[9,5,'09:05','9:05 AM'],[12,0,'12:00','12:00 PM'],[19,7,'19:07','7:07 PM'],[23,59,'23:59','11:59 PM']]) {
    const date = {getHours:()=>h, getMinutes:()=>m};
    context.prefs.clockMode = '24'; assert.equal(context.formatClock(date),expected24);
    context.prefs.clockMode = '12'; assert.equal(context.formatClock(date),expected12);
}
