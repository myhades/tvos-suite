const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {Data, localized} = require('../data/locales.cjs');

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
const legal = localized('settings/LegalText.js');
for (const lang of ['en', 'de', 'zh-Hans', 'zh-Hant', 'es', 'fr', 'ja']) {
    assert.equal(Data.get(lang).legal.length, Data.get('en').legal.length);
    assert.match(legal.content(lang), /ATLauncher/);
    const original = 'This product uses the TMDB API but is not endorsed or certified by TMDB.';
    const notice = Data.get(lang).tmdbAttribution;
    const body = legal.content(lang);
    assert.equal(body.split(original).length, 2);
    assert.equal(notice === original, lang === 'en');
    assert(body.endsWith(lang === 'en' ? original : notice + '\n' + original));
}
