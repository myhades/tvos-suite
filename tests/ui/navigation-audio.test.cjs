const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../app/ui/NavigationFeedback.qml'), 'utf8');
const events = [];
let now = 1000;
const ctx = vm.createContext({
    Accessibility: {mono:false}, previous: null, lastFocus: 0, route: '', menuDepth: 0, selection: 'tile0', focusX: 0.5, panWidth: 1,
    focusCue: 'focus_change_app_icon', silent: false, Date: {now: () => now},
    foreground:true, effectsEnabled:true, screenSaverAudio:false, player: {setAudible() {}, play: (...args) => events.push(args)}
});
for (const name of ['focusSound', 'applicationStep', 'settle']) {
    const start = source.indexOf('    function ' + name + '(');
    assert.notEqual(start, -1);
    vm.runInContext(source.slice(start, source.indexOf('\n    }', start) + 6), ctx);
}

const icon = ctx.focusCue;
ctx.settle();
assert.equal(events.length, 0);
ctx.selection = 'tile1'; ctx.settle();
assert.equal(events.at(-1)[0], icon);
assert.ok(Math.abs(events.at(-1)[1] - Math.SQRT1_2) < 1e-6);
now += 60; ctx.focusX = 1/12; ctx.selection = 'tile2'; ctx.settle();
const [, left, right] = events.at(-1);
assert.ok(left < 1 && left > right && right > 0);
now += 20; ctx.selection = 'tile3'; ctx.settle();
assert.equal(events.length, 2);
now += 480; ctx.focusX = 1; ctx.selection = 'tile4'; ctx.settle();
assert.ok(events.at(-1)[2] > .97);
assert.ok(events.at(-1)[1] < 1);
for (const [cue, l, r] of [[icon,410.49,420.10], ['focus_change_large',374.75,285.29]]) {
    for (let i=0; i<6; ++i) {
        now += 500;
        ctx.focusSound(cue, (i+.5)/6);
        const [,a,b] = events.at(-1);
        assert.ok(Math.abs(Math.hypot(a*l,b*r)/Math.min(l,r)-1)<.001);
        const db = 20*Math.log10(a*l/(b*r));
        assert.ok(Math.abs(db-[17.6,7.7,2.3,-2.3,-7.7,-17.6][i])<.1);
    }
}
function expectTransition(state, expected) {
    now += 500;
    const start = events.length;
    Object.assign(ctx, state);
    ctx.settle();
    assert.deepEqual(events.slice(start).map(([cue]) => cue), expected);
}
const small = 'focus_change_small';
for (const route of ['', '/folder']) {
    expectTransition({route}, []);
    expectTransition({menuDepth: 1, selection: 'row0', focusCue: small}, []);
    expectTransition({selection: 'row1'}, [small]);
    expectTransition({menuDepth: 2, selection: 'row0'}, []);
    expectTransition({selection: 'row1'}, [small]);
    expectTransition({menuDepth: 1}, []);
    expectTransition({menuDepth: 0, selection: 'tile4', focusCue: icon}, []);
}
expectTransition({route: ''}, []);
expectTransition({menuDepth: 1, selection: 'row0', focusCue: small}, []);
expectTransition({menuDepth: 2}, []);
expectTransition({menuDepth: 0, selection: 'tile4', focusCue: icon}, []);
expectTransition({menuDepth: 1, selection: 'row0', focusCue: small}, []);
expectTransition({menuDepth: 0, route: '/settings/top'}, []);
expectTransition({selection: 'row2'}, [small]);
expectTransition({route: '/settings/top/apps', selection: 'row0'}, []);
expectTransition({selection: 'row1'}, [small]);
expectTransition({route: '/settings/top', selection: 'row2'}, []);
expectTransition({route: '', selection: 'tile4', focusCue: icon}, []);
expectTransition({route: '/film/0/details', selection: 'button0', focusCue: small}, []);
expectTransition({selection: 'button1'}, [small]);
expectTransition({route: '/film/1/details', selection: 'button0'}, []);
const beforeSilent = events.length;
ctx.silent = true; ctx.selection = 'tile5'; ctx.settle();
ctx.silent = false; ctx.settle();
assert.equal(events.length, beforeSilent);
ctx.applicationStep(true); ctx.applicationStep(false);
assert.deepEqual(events.slice(beforeSilent), [['navigation_push', 1, 1], ['navigation_pop', 1, 1]]);
ctx.effectsEnabled = false; ctx.applicationStep(true);
assert.equal(events.length, beforeSilent + 2);
ctx.Accessibility.mono = true;
for (const cue of [icon, small, 'focus_change_large']) {
    now += 500;
    ctx.focusSound(cue, 0);
    assert.deepEqual(events.at(-1), [cue, 1, 1]);
}
console.log('PASS: focus spacing, gain, stereo balance and mono, silent context menus, page navigation and focus restoration');
