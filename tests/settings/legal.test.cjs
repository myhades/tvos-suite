const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const vm = require('node:vm');

const root = path.join(__dirname, '../..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const entries = JSON.parse(read('licenses/index.json'));
const files = new Set(entries.map(entry => entry.file));
assert.equal(files.size, entries.length);
assert.equal(entries[0].file, '../LICENSE');
assert.equal(entries[1].file, 'ATLauncher-MIT.txt');
for (const {name, file} of entries) {
    assert(name && (file === '../LICENSE' || /^(airplay\/)?[\w.-]+\.txt$/.test(file)));
    assert(read('licenses/' + file).trim().length > 40, name);
}
for (const file of fs.readdirSync(path.join(root,'licenses'), {recursive:true})) {
    if (file.endsWith('.txt')) assert(files.has(file.replaceAll('\\', '/')), file);
}
for (const [,name,version] of read('components/airplay/requirements.lock').matchAll(/^([\w-]+)==([\w.]+)/gm)) {
    assert(entries.some(e => e.name === name + ' ' + version && e.file === 'airplay/' + name + '.txt'), name);
}
const legal = vm.runInNewContext(read('app/settings/LegalText.js').replace(/^\.pragma library/, '') + ';this');
for (const lang of ['en', 'de', 'zh-Hans', 'zh-Hant', 'es', 'fr', 'ja']) {
    assert.equal(legal.copy[lang].length, legal.copy.en.length);
    assert.match(legal.content(lang), /ATLauncher/);
    assert.match(legal.content(lang), /TMDB/);
}
