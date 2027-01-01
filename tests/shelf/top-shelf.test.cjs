const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const launcher = require('../launcher-source.cjs');
const backdropSource = fs.readFileSync(path.join(__dirname, '../../app/shelf/Backdrop.qml'), 'utf8');
const TopShelf = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname,'../../app/data/TopShelf.js'),'utf8').replace('.pragma library',''),TopShelf);

const nativeFeed={source:'webos',kind:'carousel',items:[{id:'1',tmdbMatch:{tmdbId:1}}]};
assert.equal(TopShelf.sourceLabel({id:'netflix'},null,nativeFeed),'System Recommendations');
assert.equal(TopShelf.sourceLabel({id:'spotify-beehive'},{source:'custom'},nativeFeed),'API');
assert.equal(TopShelf.sourceLabel({id:'org.xbmc.kodi'},null,{source:'kodi'}),'API');
assert.equal(TopShelf.sourceLabel({id:'unknown'},null,{source:'webos',kind:'sectioned',sections:[]}),'Unsupported');

const apple = {id:'com.apple.appletv', tmdb:350, style:'carousel'};
const emptyApple = {source:'webos',kind:'carousel',items:[]};
const appleArt = {[apple.id]:[{backdrop:'apple.jpg'}]};
assert.equal(TopShelf.usesDiscovery(apple,null,emptyApple),false);
assert.equal(TopShelf.collect({[apple.id]:{disabled:true}}, {}, appleArt, [apple], 10, {})[apple.id],undefined);
for (const feed of [undefined, {source:'tmdb'}]) {
    assert.equal(TopShelf.usesDiscovery(apple,null,feed),true);
    assert.equal(TopShelf.sourceLabel(apple,null,feed),'API');
    const shelf = TopShelf.collect({}, {[apple.id]:feed}, appleArt, [apple], 10, {})[apple.id];
    assert.equal(shelf.items[0].backdrop,'apple.jpg');
}
assert.equal(TopShelf.usesDiscovery(apple,null,nativeFeed),false);
assert.equal(TopShelf.usesDiscovery(apple,{kind:'carousel',items:[]},emptyApple),false);
assert.equal(TopShelf.usesDiscovery({id:'netflix',tmdb:8},null,emptyApple),false);

function loadMethods(source, names, state) {
    const context = vm.createContext(state);
    for (const name of names) {
        const method = source.match(new RegExp('^( *)function ' + name + '\\([\\s\\S]*?^\\1}', 'm'));
        assert.ok(method, name);
        vm.runInContext(method[0], context);
    }
    return context;
}

const apps = [{id:'movie', style:'carousel', tmdb:1}, {id:'brand'}, {id:'wall', style:'row', tmdb:2}];
const items = {movie:[{backdrop:'movie.jpg'}], wall:[{card:'wall.jpg'}]};
const movie = {appIndex:0, source:'movie.jpg', status:1};
const wall = {appIndex:2, source:'wall.jpg', status:1};
const scenes = [];
const timer = {running:false, restart(){this.running=true;}, stop(){this.running=false;}};
const home = loadMethods(launcher, ['tmdbStyle','itemsOf','firstPicture','pictureReady','armReveal','showReadyPicture','commitShelf','followFocus'], {
    grid:false, returningToDock:false, apps, tmdbItems:items, shelfOverrides:{}, cols:6, prefs:{}, surface:{pictures:{itemAt:i => [movie,null,wall][i]}},
    Image:{Ready:1}, selected:0, shelfApp:0, revealedId:'', page:0, card:0,
    shelfTimer:{...timer}, revealTimer:{...timer}, render(){scenes.push(home.revealedId);}
});
Object.defineProperty(home, 'shelfViews', {get() { return TopShelf.collect(home.shelfOverrides,{},home.tmdbItems,apps,4,{},null,'en',home.prefs.tmdbOff); }});
home.shelfOverrides.movie={kind:'carousel',items:[{id:'reference',backdrop:'reference.jpg'}]};
assert.equal(home.firstPicture(0),'reference.jpg');
assert.equal(home.firstPicture(2),'wall.jpg');
delete home.shelfOverrides.movie;
home.commitShelf();
assert.equal(scenes.at(-1),'movie');
home.selected=1; home.followFocus();
home.selected=2; home.followFocus();
assert.deepEqual(scenes,['movie']); // Neither focus movement commits a scene.
home.commitShelf();
assert.deepEqual(scenes,['movie','wall']);
movie.status=2; home.selected=0; home.commitShelf();
assert.equal(scenes.at(-1),''); // A URL in the catalogue is insufficient while decoding.
movie.status=1; home.selected=1; home.showReadyPicture(0);
assert.equal(home.revealedId,'');
home.selected=0; home.followFocus();
assert.equal(home.revealedId,'movie');
assert(!home.shelfTimer.running);
home.tmdbItems.movie=[{backdrop:'new.jpg'}]; home.armReveal();
assert.equal(home.revealedId,''); // An old ready image cannot satisfy a refreshed recommendation.
for (const mediaType of ['video','music','library',undefined]) {
    home.shelfOverrides.movie={kind:'carousel',mediaType,items:[{id:'sample',backdrop:'art.jpg'}]};
    assert.equal(home.tmdbStyle(0),'carousel');
    home.prefs.tmdbOff=true;
    assert.equal(home.tmdbStyle(0),'carousel');
    home.prefs.tmdbOff=false;
}
home.prefs.tmdbOff=true;
home.shelfOverrides.movie={kind:'carousel',matchFilms:true,items:[{id:'one',card:'native.jpg'}]};
assert.equal(home.firstPicture(0),'native.jpg');
home.shelfOverrides.movie={source:'tmdb',fallback:{kind:'carousel',items:[{id:'one',card:'fallback.jpg'}]}};
assert.equal(home.firstPicture(0),'fallback.jpg');
delete home.shelfOverrides.movie;
home.prefs.tmdbOff=true; home.armReveal();
assert(!home.revealTimer.running);
home.grid=true; home.selected=1; home.followFocus();
assert.equal(home.shelfApp,0);
assert(!home.shelfTimer.running && !home.revealTimer.running);
home.grid=false; home.returningToDock=true; home.dockSeated=false; home.dockDwell={...timer};
home.followFocus();
assert(!home.shelfTimer.running && !home.dockDwell.running);
home.dockSeated=true; home.followFocus();
assert(!home.shelfTimer.running && home.dockDwell.seatedAt>0);

// A pointer can cross rows without a dy, then move again before the drawer is seated.
const landing = loadMethods(launcher, ['focusTile'], {
    tileFocusStep: 0,
    mode: 'grid', selected: 7, shelfApp: 0, returningToDock: false, shelfDirection: 1,
    row: i => Math.floor(i / 6), setMode(next) { landing.mode = next; },
    backdrop: {discardPending() {}}, carouselTimer: {stop() {}}, followFocus() {}, render() {}
});
landing.focusTile(1);
assert.equal(landing.shelfDirection, 0);
landing.focusTile(2, 1, 0);
assert.equal(landing.shelfDirection, 1);
landing.focusTile(1, -1, 0);
assert.equal(landing.shelfDirection, -1);
landing.returningToDock = false;
landing.focusTile(3, 1, 0);
assert.equal(landing.shelfDirection, 1);

// Up has a destination only when the selected app has presented interactive artwork.
let now=1000, guide=null;
const Store=loadMethods(fs.readFileSync(path.join(__dirname,'../../app/data/Store.js'),'utf8'),
    ['shelfGuide','recordShelfEntry','showShelfInstruction'], {
        Date:{now:()=>now},get:()=>guide,set:(_,value)=>{guide=value;}
    });
assert(Store.showShelfInstruction());
const navigation = loadMethods(launcher, ['enterShelf'], {
    Store,
    selected: 0, shelfApp: 0, interactiveShelf: 'none', mode: 'home', pill: 1,
    setMode(next) { navigation.mode = next; }, render() {}
});
navigation.enterShelf();
assert.equal(navigation.mode, 'home');
for (const style of ['row', 'carousel']) {
    Object.assign(navigation, {interactiveShelf: style, mode: 'home'});
    navigation.enterShelf();
    assert.equal(navigation.mode, 'shelf');
    assert.equal(navigation.pill, 0);
}

navigation.enterShelf(); // already in full screen
assert.equal(guide.opens,1);
const started=guide.started;
now=started+3*86400000-1;
assert(Store.showShelfInstruction());
now++;
assert(!Store.showShelfInstruction());
guide={started,opens:0};
assert(Store.showShelfInstruction()); // time alone never hides the instruction
now=started+1000;
for(let i=1;i<=4;i++) {
    navigation.mode='home';
    navigation.enterShelf();
    assert.equal(Store.showShelfInstruction(),i<3);
}
assert.equal(guide.opens,3);

// Reuse the ready visible cards only while they still refer to the same recommendation.
const second = {source:'second.jpg',status:1};
const textures = loadMethods(launcher,['wallTexture'],{
    cols:6, Image:{Ready:1}, surface:{pictures:{itemAt:i => i===2 ? wall : null},
    cards:{itemAt:i => i===4 || i===12 ? second : null}}
});
assert.equal(textures.wallTexture(2,0,'wall.jpg'),wall);
assert.equal(textures.wallTexture(2,1,'second.jpg'),second);
assert.equal(textures.wallTexture(-1,1,'second.jpg'),second);
assert.equal(textures.wallTexture(2,1,'changed.jpg'),null);
assert.equal(textures.wallTexture(2,3,'second.jpg'),null);
second.status=2;
assert.equal(textures.wallTexture(2,1,'second.jpg'),null);

// The same poster can occupy either slot, depending on which pair is already visible.
const album = id => ({id,name:id,card:id+'.png',shape:'square',displayAction:{contentTarget:id}});
const sections = {kind:'sectioned',mediaType:'music',sections:[
    {id:'a',title:'First',items:[album('1')]},{id:'b',title:'Next',items:[album('2')]}]};
const rows = TopShelf.project(sections,1,{}).items;
assert.deepEqual(Array.from(rows,i=>i.sectionTitle),['First','Next']);
assert.deepEqual(Array.from(TopShelf.focusButtons(rows[0])),['display']);
assert.equal(TopShelf.cardWidth(rows[0].shape),472);
const cleared = TopShelf.collect({}, {wall:{kind:'sectioned',sections:[]}}, items, apps,4,{});
assert.equal(cleared.wall.items.length,0);
const movieFeed = {kind:'carousel',style:'details',source:'webos',matchFilms:true,items:[album('1'),album('2')]};
const accepted = {tmdbId:88,mediaType:'movie',name:'Matched title',backdrop:'wide.jpg',card:'wide-card.jpg'};
const enriched = TopShelf.project(movieFeed,1,{[TopShelf.matchKey(album('2'))]:accepted});
assert.equal(enriched.items.length,1);
assert.equal(enriched.items[0].name,'Matched title');
assert.equal(enriched.items[0].backdrop,'wide.jpg');
assert.equal(enriched.items[0].displayAction.contentTarget,'2');
const grouped = {kind:'sectioned',source:'webos',matchFilms:true,sections:[]};
const art = {};
for (let g=0; g<6; g++) {
    const group = {id:'g'+g,items:[]};
    for (let i=0; i<12; i++) {
        const entry = album(g+'-'+i);
        group.items.push(entry);
        if (g && i>1) art[TopShelf.matchKey(entry)] = {...accepted,tmdbId:i};
    }
    grouped.sections.push(group);
}
const capped = TopShelf.project(grouped,1,art).items;
assert.equal(capped.length,32);
assert.equal(capped[0].id,'1-2');
assert.equal(capped[31].id,'4-9');
assert.equal(TopShelf.project({kind:'inset',items:grouped.sections[0].items},10,{}).items.length,4);
assert.deepEqual(Array.from(TopShelf.focusButtons(enriched.items[0])), ['play','display']);
assert.equal(enriched.items[0].playAction, enriched.items[0].displayAction);
const direct = TopShelf.project({kind:'carousel',items:[{...album('1'),playAction:{contentTarget:'watch'}}]},1,{}).items[0];
assert.equal(direct.playAction.contentTarget,'watch');
assert.equal(direct.displayAction.contentTarget,'1');
const infoOnly = TopShelf.project({kind:'carousel',items:[{...album('1'),explicitActions:true}]},1,{}).items[0];
assert.deepEqual(Array.from(TopShelf.focusButtons(infoOnly)), ['display']);
const primary = {...movieFeed, fallback:{source:'tmdb', presentation:{
    sort:{by:'release_date',order:'desc'}, filter:{min_year:2024}, limit:1}}};
const discovery = {[apple.id]:[{year:2022},{year:2025,releaseDate:'2025-01-01'},{year:2025,releaseDate:'2025-04-02'}]};
const resolve = art => TopShelf.collect({}, {[apple.id]:primary}, discovery, [apple], 10, art)[apple.id];
const backup = resolve({});
assert.equal(backup.items[0].releaseDate,'2025-04-02');
assert.equal(backup.candidates.length,2);
assert.equal(resolve({[TopShelf.matchKey(album('1'),apple.id)]:accepted}).items[0].name,accepted.name);

const amazon = {kind:'sectioned',sections:[{items:[{...album('1'),largeCard:'large.jpg'}]}]};
assert.equal(TopShelf.project(amazon,1,{}).items[0].card,'large.jpg');
assert.equal(TopShelf.project(amazon,1,{},{'large.jpg':true}).items[0].card,'1.png');
const matcher=vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname,'../../app/data/Tmdb.js'),'utf8').replace('.pragma library',''),matcher);
const matches={total_pages:1,results:[{media_type:'movie',title:'Same',release_date:'2004-01-01'}, {media_type:'tv',name:'Same',first_air_date:'2025-01-01'}]};
assert.equal(matcher.eligibleWorks({name:'Same'}, matches).length,2);
assert.equal(matcher.eligibleWorks({name:'Same',year:2025},matches)[0].media_type,'tv');
assert(matcher.matchesAlias('守护你，遇见爱',{alternative_titles:{titles:[{title:'守护你，遇见爱'}]}}));
assert(!matcher.matchesAlias('守护你',{alternative_titles:{titles:[{title:'守护你，遇见爱'}]}}));
assert.equal(matcher.localizedOverview({overview:'原文',translations:{translations:[
    {iso_639_1:'zh',iso_3166_1:'SG',data:{overview:'同一作品的完整简介'}},
    {iso_639_1:'en',iso_3166_1:'US',data:{overview:'An even longer synopsis in another language.'}}
]}},'zh-CN'),'同一作品的完整简介');
{
    const art = {};
    const images = {backdrops:[{iso_639_1:'en',file_path:'/english.jpg'},
        {iso_639_1:'zh',file_path:'/zh.jpg'},{iso_639_1:null,file_path:'/textless.jpg'}],
        logos:[{iso_639_1:'en',file_path:'/english.png'}]};
    matcher.setArtwork(art,{images,backdrop_path:'/english.jpg'},'zh');
    assert(art.backdrop.endsWith('/textless.jpg'));
    assert.equal(art.logo,''); // TitleMark renders the translated title instead of an English logo.
    images.logos.push({iso_639_1:'zh',file_path:'/chinese.png'});
    matcher.setArtwork(art,{images},'zh');
    assert(art.logo.endsWith('/chinese.png'));
}
// A rooted TV and the offline snapshot must make the same decision on ambiguous and translated titles.
function matchWith(item, responses) {
    let result;
    matcher.artworkFor('test',item,'en-US',value => { result=value; },(url, reply) => reply(responses(new URL(url).pathname)));
    return result;
}
const remake={id:1,media_type:'movie',title:'Twin',release_date:'1990-01-01',backdrop_path:'/art.jpg'};
const newer={...remake,id:2,release_date:'2020-01-01'};
const details = path => path.includes('/search/') ? {results:[remake,newer],total_pages:1} :
    path.endsWith('/1') ? remake : newer;
assert.equal(matchWith({name:'Twin'},details).tmdbId,undefined);
assert.equal(matchWith({name:'Twin',year:1990},details).tmdbId,1);
assert.equal(matchWith({name:'Twin',year:1980},details).tmdbId,undefined);
assert.equal(matchWith({name:'Twin'},() => null),null);
assert.equal(matchWith({name:'Other translation',imdbId:'tt12345'},path =>
    path.includes('/find/') ? {movie_results:[{...remake,media_type:undefined}]} : remake).tmdbId,1);
const show={id:3,media_type:'tv',name:'The Series',first_air_date:'2020-03-01',
    seasons:[{season_number:2,air_date:'2022-04-01'}],backdrop_path:'/art.jpg',
    translations:{translations:[{data:{name:'Alternate Show Title'}}]}};
const series=path => path.includes('/search/') ? {results:[show],total_pages:1} : show;
assert.equal(matchWith({name:'Alternate Show Title',season:2,year:2022},series).tmdbId,3);
assert.equal(matchWith({name:'Alternate Show Title',season:2,year:2023},series).tmdbId,undefined);
function scrollWall(tiles) {
    const offsets = TopShelf.wallLayout(tiles, 48);
    let x = 0;
    return focus => (x = TopShelf.wallScroll(x, focus, offsets, tiles, 1740));
}
const wide = scrollWall([{}, {}, {}, {}]);
for (const [focus, expected] of [[0,0],[1,0],[2,876],[1,876],[2,876],[3,1764],[2,1764],[1,888],[0,0]])
    assert.equal(wide(focus), expected);
assert.equal(scrollWall([{}, {}])(1), 0);
const portraits = Array.from({length:16}, () => ({shape:'poster'}));
const pan = scrollWall(portraits);
assert.equal(pan(4), 0); // Five full posters between the two Dock margins.
assert.equal(pan(5), 350);
assert.equal(pan(15), 3960);
assert.equal(pan(14), 3960); // Reversing focus leaves this viewport in place.
const mixed = [{shape:'poster'}, {shape:'square'}, {}, {shape:'poster'}, {}];
const lastMixed = mixed.length - 1, offsets = TopShelf.wallLayout(mixed, 48);
assert.equal(offsets[lastMixed] + TopShelf.cardWidth(mixed[lastMixed].shape) - scrollWall(mixed)(lastMixed), 1740);
assert.equal(scrollWall(portraits.slice(0,4))(3), 0);
assert.equal(TopShelf.headingOrigin(720, 0, 2820, 916), 720);
assert.equal(TopShelf.headingOrigin(2160, 0, 2820, 916), 1904); // The next heading pushes the whole title.
assert.equal(TopShelf.headingOrigin(2160, 2880, 5700, 1010), 2880);

const back={ready:false,failed:false};
const source={key:'initial',appId:'a'};
const bg=loadMethods(backdropSource,['discardPending','show','checkReady'],{
    queued:null,pending:null,pageDirection:0,back,front:{scene:source},shownScene:source,fade:{running:false},shown(){}
});
bg.show({key:'loading',appId:'b',src:'loading.jpg'});
assert.equal(bg.pending.appId,'b');
bg.discardPending();
back.ready=true; bg.checkReady(back);
assert.equal(bg.shownScene,source); // A departed app's late completion cannot replace the visible shelf.
back.ready=false; bg.fade.running=true; bg.show({key:'old'}); bg.show({key:'new'});
assert.equal(bg.queued.key,'new');
bg.show(source); assert.equal(bg.queued,null);
// A new request is allowed once the seam has covered 82% of the current turn.
const gate = loadMethods(backdropSource,['acceptsManualPage'],{
    turning:false, pageDirection:0, pathStart:0, pageProgress:1, queued:null, pending:null, rewindBridge:false
});
const turns = [];
const carousel = loadMethods(launcher,['turnPage'],{
    itemsOf:() => [{backdrop:'a'},{backdrop:'b'},{backdrop:'c'}], shelfApp:0, page:2, pill:1,
    backdrop:gate, pagerIdle:{arm(){}}, surface:{rewind:{status:1,source:'b'}}, Image:{Ready:1},
    render:turn => turns.push([turn.direction,turn.automatic,turn.wrap,turn.bridge])
});
carousel.turnPage(1,false);
assert.equal(turns.length,0);
carousel.turnPage(1,true);
assert.equal(carousel.page,1);
assert.equal(carousel.pill,0);
carousel.page=0;
carousel.turnPage(-1,false);
assert.equal(carousel.page,0);
carousel.turnPage(1,false);
Object.assign(gate, {turning:true, pageDirection:1, pageProgress:0.819});
carousel.turnPage(-1,false); carousel.turnPage(1,false);
assert.deepEqual(turns,[[-1,true,true,true],[1,false,false,false]]);
carousel.itemsOf=()=>[1,2]; carousel.turnPage(1,true);
assert.equal(carousel.page,0); assert.equal(turns.at(-1)[3],false);
carousel.itemsOf=() => [1];
carousel.turnPage(1,true);
assert.equal(turns.length,3);

carousel.itemsOf=()=>[1,2,3,4];
gate.pageProgress=0.82;
carousel.turnPage(1,false);
assert.equal(carousel.page,1);
gate.queued={turn:{}};
carousel.turnPage(1,false); carousel.turnPage(-1,false);
assert.equal(carousel.page,1);
Object.assign(gate,{queued:null,pending:{turn:{}},pageDirection:0});
assert.equal(gate.acceptsManualPage(),false);
Object.assign(gate,{pending:null,pageDirection:1,pageProgress:0.85});
carousel.turnPage(-1,false);
assert.equal(carousel.page,0);
Object.assign(gate,{pageDirection:-1,pathStart:0.15,pageProgress:0.83});
assert.equal(gate.acceptsManualPage(),false);
gate.pageProgress=0.85;
assert.equal(gate.acceptsManualPage(),true);
gate.rewindBridge=true;
assert.equal(gate.acceptsManualPage(),false);

const hold = { running:false, heldPage:'', starts:0,
    restart(){ this.running=true; this.starts++; }, stop(){ this.running=false; } };
const scheduling = loadMethods(launcher,['scheduleCarousel'],{
    shelfVisible:true,
    returningToDock:false, editing:false, carouselMs:11500, settings:{open:false}, selected:0, shelfApp:0, mode:'home', page:0, pill:0, apps:[{id:'a'}],
    itemsOf:() => [{backdrop:'a.jpg'},{backdrop:'b.jpg'}], styleOf:() => 'carousel',
    shownScene:{key:'a1',appId:'a',style:'carousel',src:'a.jpg'}, carouselTimer:hold
});
scheduling.scheduleCarousel(); scheduling.scheduleCarousel();
assert.equal(hold.starts,1);
scheduling.page=1; scheduling.scheduleCarousel();
assert.equal(hold.starts,2); // A failed download must not block subsequent automatic pages.
scheduling.shownScene={key:'a2',appId:'a',style:'carousel',src:'b.jpg'};
scheduling.scheduleCarousel(); assert.equal(hold.starts,3);
scheduling.mode='shelf'; scheduling.scheduleCarousel();
assert.equal(hold.running,false);
scheduling.mode='home'; scheduling.scheduleCarousel();
assert.equal(hold.running,true);
scheduling.returningToDock=true; scheduling.scheduleCarousel();
assert.equal(hold.running,false);
scheduling.returningToDock=false;
scheduling.editing=true; scheduling.scheduleCarousel();
assert.equal(hold.running,false);
scheduling.editing=false; scheduling.scheduleCarousel();
assert.equal(hold.running,true);
scheduling.shelfVisible=false; scheduling.scheduleCarousel();
assert.equal(hold.running,false);
scheduling.shelfVisible=true; scheduling.scheduleCarousel();
assert.equal(hold.running,true);
scheduling.settings.open=true;
scheduling.scheduleCarousel(); assert.equal(hold.running,false);

const curves = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../app/design/motion/Curves.js'), 'utf8').replace(/^\.pragma library/, ''), curves);
const motion = vm.createContext({ Curves: curves });
const shelfMotion = fs.readFileSync(path.join(__dirname,'../../app/shelf/ShelfMotion.js'),'utf8');
vm.runInContext(shelfMotion.replace(/^\.(?:pragma|import).*$/gm,''),motion);
assert.equal(motion.drawerFrostAt(0), 0);
assert.equal(motion.drawerFrostAt(1), 1);
assert(motion.drawerFrostAt(0.10) < 0.01);
assert(Math.abs(motion.drawerFrostAt(0.36) - 0.29) < 0.01);
assert(Math.abs(motion.drawerFrostAt(0.75) - 0.90) < 0.01);
assert(Math.abs(motion.drawerShadeAt(0.65) - 0.90) < 0.01);
for (let step = 1; step <= 100; step++)
    assert(motion.drawerFrostAt(step / 100) > motion.drawerFrostAt((step - 1) / 100));
for (const timing of [motion.manualPage,motion.automaticPage,motion.wrapPage,motion.bridgePage,motion.landingPage]) {
    let x=0, y=0;
    for (let i=0; i<timing.curve.length; i+=2) {
        assert(timing.curve[i]>x && timing.curve[i+1]>=y && timing.curve[i+1]<=1);
        x=timing.curve[i]; y=timing.curve[i+1];
    }
    assert.equal(x,1); assert.equal(y,1);
    for (let i=4; i<timing.curve.length; i+=6)
        assert(Math.abs(curves.progressAt(timing,timing.curve[i])-timing.curve[i+1])<1e-9);
    let previous = 0;
    for (let step=1; step<=100; step++) {
        const value = curves.progressAt(timing,step/100);
        assert(value>=previous && value<=1);
        previous=value;
    }
}
const geometry = loadMethods(backdropSource,['pageOffset'],{
    width:1920, pageDirection:1, rewindBridge:false, pageProgress:0.4, pathStart:0, outgoingStart:0, incomingStart:1920*motion.pageTravel, Motion:motion
});
const leaving=geometry.pageOffset(false), entering=geometry.pageOffset(true);
assert(Math.abs(entering-leaving-1920*motion.pageTravel)<1e-8);
geometry.outgoingStart=entering; geometry.incomingStart=leaving;
geometry.pageDirection=-1; geometry.pathStart=0.6; geometry.pageProgress=0.6;
assert(Math.abs(geometry.pageOffset(true)-leaving)<1e-8);
assert(Math.abs(geometry.pageOffset(false)-entering)<1e-8);
geometry.rewindBridge=true; geometry.pageProgress=0.5; geometry.pathStart=0;
geometry.outgoingStart=0; geometry.incomingStart=-1920*motion.pageTravel;
assert.equal(geometry.pageOffset(false),960);
assert(Math.abs(geometry.pageOffset(true)+960*motion.pageTravel)<1e-8);
console.log('PASS: Dock dwell, artwork readiness, bounded manual paging and automatic rewind');
