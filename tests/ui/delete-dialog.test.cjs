const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const launcher = require('../launcher-source.cjs');
const dialogSource = fs.readFileSync(path.join(__dirname, '../../app/ui/ConfirmDialog.qml'), 'utf8');

function methods(source, names, runtime) {
    for (const name of names) {
        const method = source.match(new RegExp('^( *)function ' + name + '\\([\\s\\S]*?^\\1}', 'm'));
        assert.ok(method, name);
        vm.runInContext(method[0], runtime);
    }
}

const removed = [];
const settle = {
    running: false,
    start() { this.running = true; },
    stop() { this.running = false; }
};
const Qt = { Key_Left: 1, Key_Right: 2, Key_Up: 3, Key_Down: 4 };
const dialog = vm.createContext({ Qt, settle, motion: {running:false}, initialFocus: {stop() {}}, dismissed() {}, shown: false, notices: [], Ui: {text: key => key} });
dialog.reveal = 0;
dialog.deferNotices = false;
Object.defineProperty(dialog,'active',{get(){return !!this.prepared;}});
Object.defineProperty(dialog,'singleButton',{get(){return this.actionRole==='notice';}});
Object.defineProperty(dialog,'stacked',{get(){return !!this.stackedActions?.length;}});
methods(dialogSource, ['prepare', 'navigate', 'presentActions', 'showActions', 'present', 'dismiss', 'alert', 'showNextNotice'], dialog);

let confirmed = 0;
dialog.presentActions('Reset', '', [{act() { confirmed++; }}], {});
assert.equal(dialog.choice, 1);
dialog.shown = true;
dialog.navigate(Qt.Key_Left);
assert.equal(dialog.choice, 1);
dialog.navigate(Qt.Key_Up);
assert.equal(dialog.choice, 0);
dialog.dismiss(true);
assert.equal(confirmed, 1);

const app = { id: 'test-player', name: 'Player' };
const home = vm.createContext({
    access: {blocked:()=>false,guard:(key,action)=>action()},
    operationLocked: false,
    renameAfterMenu: '',
    Qt, Ui: {text: s => s, appName: a => a.name}, settings: {open: false}, deleteApp: a => removed.push(a.id), okDown: false, confirmDialog: dialog, appMenu: { rows: [{ id: 'delete' }], index: 0, visible: true },
    menuFocusDelay: {stop() {}}, folderMenu: { shown: false }, menuApp: app, touchEditTimer() {}, okGap: {running: false},
    isOk: key => key === 5, isBack: key => key === 6
});
methods(launcher, ['menuActivate', 'closeMenu', 'askDelete', 'presentDelete', 'keyDown'], home);
home.menuActivate();
dialog.blocking = true;
assert.equal(home.menuApp, null);
assert.equal(settle.running, false);
assert.equal(dialog.choice, 0);
home.keyDown(Qt.Key_Right, false); // The context menu is still disappearing.
home.keyDown(5, true);
assert.equal(dialog.choice, 0);
dialog.present();
assert(settle.running);
home.keyDown(6, false); // Cancel the handoff itself.
assert.equal(dialog.acceptAction, null);
assert(!settle.running);
dialog.present();
assert(!settle.running);

function open() {
    home.askDelete(app, false);
    settle.stop();
    dialog.shown = true;
    home.okSuppress = false;
}
open();
home.keyDown(5, false); // Default action is Cancel.
assert.deepEqual(removed, []);
open();
home.keyDown(Qt.Key_Right, false);
home.keyDown(5, true); // A held OK cannot uninstall.
assert.deepEqual(removed, []);
home.keyDown(Qt.Key_Left, false);
home.keyDown(5, false);
assert.deepEqual(removed, []);
open();
home.keyDown(Qt.Key_Right, false);
home.keyDown(5, false);
home.keyDown(5, true);
assert.deepEqual(removed, ['test-player']);
const quits = [];
home.quitApp = target => quits.push(target.id);
home.menuApp = app;
home.appMenu.rows = [{id:'quit'}];
home.appMenu.shown = true;
home.menuActivate();
assert.equal(home.appMenu.shown, false);
assert.equal(home.menuApp, null);
assert.equal(dialog.active, false);
assert.deepEqual(quits, ['test-player']);
home.settings.open = true;
home.settings.stack = [{page:'apps'}, {page:'app:test-player'}];
home.refreshSettings = () => {};
home.askDelete(app, false);
dialog.shown = true;
dialog.dismiss(false);
assert.equal(home.settings.stack.length, 2);
home.askDelete(app, false);
dialog.shown = true;
dialog.choice = 1;
dialog.dismiss(true);
assert.equal(home.settings.stack.length, 1);
assert.equal(removed.length, 2);

let primaryAccepted = false;
dialog.prepare('Restart?', 'Example', 'Restart', 'primary', () => { primaryAccepted = true; });
dialog.present(false);
assert.equal(dialog.choice, 0);
assert.equal(dialog.actionRole, 'primary');
dialog.dismiss(true);
assert.equal(primaryAccepted, false);
dialog.alert('Unable to Open “Player”','Unknown error.');
dialog.alert('Unable to Open “Player”','Unknown error.');
assert.equal(dialog.notices.length,0);
assert.equal(dialog.actionLabel,'OK');
assert.equal(dialog.choice,0);
assert.equal(dialog.acceptAction,null);
dialog.shown=true;
home.keyDown(Qt.Key_Right,false);
assert.equal(dialog.choice,0);
home.okSuppress=false;
home.keyDown(5,false);
assert.equal(dialog.prepared,false);
console.log('PASS: modal handoff, cancel, navigation and single explicit delete');

// An acknowledgement alone cannot remove a tile. System inventory decides whether to fade it.
const inventory = {Player: {folderPath: '/media/developer/apps/Player'}, Other: {}};
let reply, uri, updates = 0, failure;
const removal = vm.createContext({
    installed: inventory, removalRequests: {}, fadingRemovals: {}, pendingInventory: null,
    appsRefresh: {start() {}}, removalFinish: {restart() { this.running = true; }, stop() { this.running = false; }},
    Ui: {text: (s,name) => s.replace('%1', name), appName: a => a.id}, deletable: () => true,
    call(address, payload, cb) { uri = address; reply = cb; }, readApps() {},
    reportFailure(title,result) { failure = [title,result.errorText]; }, updateApps() { updates++; }
});
methods(launcher, ['deleteApp', 'receiveInventory'], removal);
removal.deleteApp({id: 'Player'});
assert.match(uri, /dev\/remove$/);
reply({returnValue: false, errorText: 'denied'});
assert.deepEqual(failure, ['Unable to Delete “Player”','denied']);
assert(!removal.removalRequests.Player && !removal.fadingRemovals.Player);
removal.deleteApp({id: 'Other'});
assert.match(uri, /Service\/remove$/);
reply({returnValue: true});
removal.receiveInventory(inventory);
assert.equal(updates, 1);
assert(!removal.fadingRemovals.Other);
removal.receiveInventory({Player: inventory.Player});
assert(removal.removalFinish.running && removal.fadingRemovals.Other);
assert(removal.installed.Other && !removal.pendingInventory.Other);
removal.receiveInventory(inventory);
assert(!removal.removalFinish.running && removal.installed.Other && !removal.fadingRemovals.Other);
console.log('PASS: installer denial, acknowledgement, confirmed removal and inventory reversal');
