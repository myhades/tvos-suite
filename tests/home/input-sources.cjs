const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const catalog = vm.createContext({});
const source = fs.readFileSync(path.join(__dirname, '../../app/data/Catalog.js'), 'utf8');
vm.runInContext(source.replace('.pragma library', ''), catalog);
const hdmi = 'com.webos.app.hdmi2';
const installed = { netflix: {}, extra: { visible: true } };
const state = { order: ['extra', 'netflix'] };
function arrange(mode, connected, icon) {
    return catalog.arrange(installed, state, [catalog.OWN_ID], {
        sources: [{ id: hdmi, label: 'HDMI 2', connected }],
        sourcePrefs: { [hdmi]: { mode, icon, name: 'Soundbar' } }
    });
}
for (const [mode, connected, visible] of [
    ['Automatic', false, false], ['Automatic', true, true],
    ['On', false, true], ['Off', true, false]
]) {
    const {apps, candidates} = arrange(mode, connected);
    assert.equal(apps.some(a => a.id === hdmi), visible);
    assert.equal(apps.some(a => a.gap), false);
    assert.equal(candidates.some(a => a.id === hdmi), false);
    if (visible) {
        assert.equal(apps.at(-1).name, 'Soundbar');
        assert(catalog.movable(apps.at(-1)));
    }
}
state.order.unshift(hdmi);
assert.equal(arrange('On', true).apps[0].id, hdmi);
installed[hdmi] = { iconColor: '#6d757f', tileIcon: 'appicons/hdmi.png' };
for (const key of Object.keys(catalog.inputIcons)) {
    const tile = arrange('On',true,key).apps[0];
    assert.equal(tile.color, installed[hdmi].iconColor);
    assert.equal(tile.icon, catalog.inputIcon(key));
    assert.equal(tile.shelfIcon, tile.icon);
}
for (const key of ['', '../invalid']) {
    assert.equal(arrange('On',true,key).apps[0].icon,catalog.dataUrl(installed[hdmi].tileIcon));
}
console.log('PASS: input visibility modes, rename, inline placement and saved order');
