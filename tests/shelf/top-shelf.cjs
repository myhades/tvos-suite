const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function loadMethods(file, names, state) {
    const source = fs.readFileSync(path.join(__dirname, '../../app', file), 'utf8');
    const context = vm.createContext(state);
    for (const name of names) {
        const start = source.indexOf('    function ' + name + '(');
        assert.notEqual(start, -1, name);
        const end = source.indexOf('\n    }', start) + 6;
        vm.runInContext(source.slice(start, end), context);
    }
    return context;
}

const apps = [{id:'movie', style:'carousel', tmdb:1}, {id:'brand'}, {id:'wall', style:'row', tmdb:2}];
const items = {movie:[{backdrop:'movie.jpg'}], wall:[{card:'wall.jpg'}]};
const movie = {appIndex:0, source:'movie.jpg', status:1};
const wall = {appIndex:2, source:'wall.jpg', status:1};
const scenes = [];
const timer = {running:false, restart(){this.running=true;}, stop(){this.running=false;}};
const home = loadMethods('home/Home.qml', ['itemsOf','firstPicture','pictureReady','armReveal','showReadyPicture','commitShelf','followFocus'], {
    grid:false, returningToDock:false, apps, tmdbItems:items, shelfOverrides:{}, cols:6, prefs:{}, firstPictures:{itemAt:i => [movie,null,wall][i]},
    Image:{Ready:1}, selected:0, shelfApp:0, revealedId:'', page:0, card:0,
    shelfTimer:{...timer}, revealTimer:{...timer}, render(){scenes.push(home.revealedId);}
});
home.shelfOverrides.movie=[{backdrop:'reference.jpg'}];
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
const landing = loadMethods('home/Home.qml', ['focusTile'], {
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
const navigation = loadMethods('home/Home.qml', ['enterShelf'], {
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

// Reuse the ready visible cards only while they still refer to the same recommendation.
const second = {source:'second.jpg',status:1};
const textures = loadMethods('home/Home.qml',['wallTexture'],{
    cols:6, Image:{Ready:1}, firstPictures:{itemAt:i => i===2 ? wall : null},
    wallPictures:{itemAt:i => i===4 || i===12 ? second : null}
});
assert.equal(textures.wallTexture(2,0,'wall.jpg'),wall);
assert.equal(textures.wallTexture(2,1,'second.jpg'),second);
assert.equal(textures.wallTexture(-1,1,'second.jpg'),second);
assert.equal(textures.wallTexture(2,1,'changed.jpg'),null);
assert.equal(textures.wallTexture(2,3,'second.jpg'),null);
second.status=2;
assert.equal(textures.wallTexture(2,1,'second.jpg'),null);

// The same poster can occupy either slot, depending on which pair is already visible.
const wallWindow = loadMethods('shelf/ShelfFace.qml', ['windowStart'], {});
let firstVisible = 0;
for (const [focus, expected] of [[0,0],[1,0],[2,1],[1,1],[2,1],[3,2],[2,2],[1,1],[0,0]]) {
    firstVisible = wallWindow.windowStart(firstVisible, focus, 4);
    assert.equal(firstVisible, expected);
}
assert.equal(wallWindow.windowStart(2, 1, 2), 0); // A shorter list still fills both slots.
assert.equal(wallWindow.windowStart(1, 0, 1), 0);

const back={ready:false,failed:false};
const source={key:'initial',appId:'a'};
const bg=loadMethods('shelf/Backdrop.qml',['discardPending','show','checkReady'],{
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
const gate = loadMethods('shelf/Backdrop.qml',['acceptsManualPage'],{
    turning:false, pageDirection:0, pathStart:0, pageProgress:1, queued:null, pending:null, rewindBridge:false
});
const turns = [];
const carousel = loadMethods('home/Home.qml',['turnPage'],{
    itemsOf:() => [{backdrop:'a'},{backdrop:'b'},{backdrop:'c'}], shelfApp:0, page:2, pill:1,
    backdrop:gate, pagerIdle:{arm(){}}, rewindPicture:{status:1,source:'b'}, Image:{Ready:1},
    render:(fresh,turn) => turns.push([turn.direction,turn.automatic,turn.wrap,turn.bridge])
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
const scheduling = loadMethods('home/Home.qml',['scheduleCarousel'],{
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
scheduling.settings.open=true;
scheduling.scheduleCarousel(); assert.equal(hold.running,false);

const motion = vm.createContext({});
const shelfMotion = fs.readFileSync(path.join(__dirname,'../../app/shelf/ShelfMotion.js'),'utf8');
vm.runInContext(shelfMotion.replace(/^\.pragma library/,''),motion);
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
        assert(Math.abs(motion.progressAt(timing,timing.curve[i])-timing.curve[i+1])<1e-9);
    let previous = 0;
    for (let step=1; step<=100; step++) {
        const value = motion.progressAt(timing,step/100);
        assert(value>=previous && value<=1);
        previous=value;
    }
}
const geometry = loadMethods('shelf/Backdrop.qml',['pageOffset'],{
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
