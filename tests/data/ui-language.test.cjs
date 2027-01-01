const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = path.join(__dirname, '../../app');
const {Data, localized} = require('./locales.cjs');
const messages = localized('data/Messages.js');
for (const [tag, expected] of Object.entries({
    'de_AT': 'de', 'de-DE': 'de', 'zh-Hans-HK': 'zh-Hans', 'zh-Hant-CN': 'zh-Hant',
    'zh-HK': 'zh-Hant', 'zh_MO': 'zh-Hant', 'zh-CN': 'zh-Hans', 'en-US': 'en', 'fr-FR': 'fr', 'es_MX':'es', 'ja-JP':'ja', 'it-IT':'en'
})) assert.equal(messages.resolve('auto', tag), expected);
assert.equal(messages.resolve('de', 'zh-CN'), 'de');
for (const language of ['en','de','zh-Hans','zh-Hant','es','fr','ja']) {
    const options = Array.from(messages.languageChoices(language));
    assert.deepEqual(options.slice(0, 2), ['auto', language]);
    assert.deepEqual(options.slice(2), ['de', 'en', 'es', 'zh-Hant', 'fr', 'zh-Hans', 'ja'].filter(tag => tag !== language));
    assert.deepEqual(options.slice().sort(), ['auto', 'de', 'en', 'es', 'fr', 'ja', 'zh-Hans', 'zh-Hant']);
}
assert.equal(messages.genres('zh-Hant', 'Science Fiction / Adventure'), '科幻 / 冒險');
assert.equal(messages.genres('de', '科幻 / Guest category', [878, 999]), 'Science-Fiction / Guest category');
assert.equal(messages.genres('zh-Hans', '', [12]), '冒险');
assert.equal(messages.format('zh-Hans', 'Delete “%1”?', 'Settings %2'), '要删除“Settings %2”吗？');
assert.equal(messages.format('en', 'Folder'), 'Folder');
const warning = 'Deleting this app will also delete its data.';
for (const tag of ['zh_Hant_TW', 'zh-HK', 'zh-MO']) {
    const language = messages.resolve('auto', tag);
    assert.equal(messages.format(language, warning), '刪除此App也會刪除其資料。');
    assert.equal(messages.format(language, 'LIVE'), '直播');
    assert.equal(messages.greetingOrder(language)[0], 'zh-Hant');
}
assert.equal(messages.format('es', 'Quit App'), 'Salir de la app');
assert.equal(messages.format('en', '%1 Minutes', 1), '1 Minute');
assert.equal(messages.format('fr', '%1 Minutes', 2), '2 minutes');
assert.equal(messages.format('zh-Hans', 'LIVE'), '实时');
const setup = localized('setup/SetupPages.js');
const aerials = JSON.parse(fs.readFileSync(path.join(app, 'screensaver/aerials/catalog.json'), 'utf8'));
for (const language of ['en', ...messages.languages]) {
    const pages = setup.pages(language);
    for (const [key, source] of Object.entries(setup.pages('en'))) {
        const fields = [pages[key]].flat();
        assert.equal(fields.length, [source].flat().length, language + ' ' + key);
        assert(fields.every(value => value.trim()), language + ' ' + key);
    }
    for (const item of aerials) assert(item.names[language]?.trim(), item.id + ' ' + language);
}
assert.equal(setup.pages('zh-Hant').privacy[0], '資料與隱私權');
const english = Data.get('en');
const sources = new Set(Object.values(english.messages));
assert.equal(sources.size, Object.keys(english.messages).length);
function check(base, value, key) {
    if (typeof base === 'string') {
        assert.equal(typeof value, 'string', key);
        assert(value.trim(), key);
        assert.deepEqual((value.match(/%[12]/g) || []).sort(), (base.match(/%[12]/g) || []).sort(), key);
        return;
    }
    assert.equal(Array.isArray(value), Array.isArray(base), key);
    assert.deepEqual(Object.keys(value).sort(), Object.keys(base).sort(), key);
    for (const field of Object.keys(base)) check(base[field], value[field], key + '.' + field);
}
for (const language of Data.tags) {
    const raw = Data.read(language);
    check(english, raw, language);
    assert.deepEqual(Object.keys(Data.read('regions/' + language)).sort(), Object.keys(messages.Data.regions('en')).sort());
    for (const [id, source] of Object.entries(english.messages))
        assert.equal(messages.format(language, source), raw.messages[id], language + '.' + id);
}
for (const file of fs.readdirSync(app, {recursive: true}).filter(name => name.endsWith('.qml'))) {
    const source = fs.readFileSync(path.join(app,file),'utf8');
    for (const match of source.matchAll(/Ui\.text\(("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')/g)) {
        const key = vm.runInNewContext(match[1]);
        assert(sources.has(key), file + ': ' + key);
    }
}
const ui = fs.readFileSync(path.join(app, 'ui/Ui.qml'), 'utf8');
const appName = ui.match(/function appName\(app\) \{[\s\S]*?\n    \}/)[0];
const display = vm.createContext({spaced:messages.spaced, Catalog: {SETTINGS_ID: 'tvos-suite.settings'}, text: key => messages.format('de', key)});
vm.runInContext(appName, display);
assert.equal(display.appName({id: 'tvos-suite.settings', name: 'Settings'}), 'Einstellungen');
assert.equal(display.appName({id: 'third.party', name: 'Settings'}), 'Settings');
assert.equal(display.appName({id: 'folder:1', name: 'Folder'}), 'Folder');
assert.equal(messages.spaced('中文42号'), '中文\u200942\u2009号');
assert.equal(messages.spaced('Sony 条形音响，4K'), 'Sony 条形音响，4K');
assert.equal(messages.spaced('第0集'), '第\u20090\u2009集');
console.log('PASS: language resolution, translation coverage, placeholders and original app names');
