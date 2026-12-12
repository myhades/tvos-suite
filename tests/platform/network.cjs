const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const network = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../app/data/Network.js'), 'utf8')
    .replace('.pragma library', ''), network);

const links = {
    returnValue: true,
    wired: { state: 'connected', interfaceName: 'eth0', ipAddress: '192.0.2.1' },
    wifi: { state: 'connected', interfaceName: 'wlan0', ipAddress: '192.0.2.2', ssid: 'Test Wi-Fi', dns1: '192.0.2.53' }
};
const info = { wifiInfo: { macAddress: '02:00:00:00:00:02' } };
const route = (name, metric) => name + ' 00000000 01000000 0003 0 0 ' + metric + ' 00000000';
for (const [wired, wifi, expected] of [[20, 5, 'wifi'], [5, 20, 'wired']]) {
    const state = network.status(links, info, { ipv4: [route('eth0',wired),route('wlan0',wifi)].join('\n') });
    assert.equal(state.active, expected);
    assert.equal(state.ip, links[expected].ipAddress);
    assert.equal(state.mac, expected === 'wifi' ? info.wifiInfo.macAddress : '');
    assert.equal(state.dns, expected === 'wifi' ? '192.0.2.53' : '');
    assert.ok(state.wired && state.wifi);
}
assert.equal(network.status(links, info, {}).active, '');
assert.equal(network.status(links, info, {ipv4:route('tun0',1)}).active, '');
assert.equal(network.status({...links,wired:{state:'disconnected'}}, info, {}).ssid, 'Test Wi-Fi');
assert.equal(network.status({returnValue:true}, {}, {}).active, '');
assert.equal(network.status({returnValue:false}, {}, {}).known, false);
