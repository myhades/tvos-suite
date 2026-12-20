const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = path.join(__dirname, '../../app');
const messages = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(app, 'data/Messages.js'), 'utf8').replace('.pragma library', ''), messages);
for (const [tag, expected] of Object.entries({
    'de_AT': 'de', 'de-DE': 'de', 'zh-Hans-HK': 'zh-Hans', 'zh-Hant-CN': 'zh-Hant',
    'zh-HK': 'zh-Hant', 'zh_MO': 'zh-Hant', 'zh-CN': 'zh-Hans', 'en-US': 'en', 'fr-FR': 'en'
})) assert.equal(messages.resolve('auto', tag), expected);
assert.equal(messages.resolve('de', 'zh-CN'), 'de');
for (const language of ['en','de','zh-Hans','zh-Hant']) {
    const options = Array.from(messages.languageChoices(language));
    assert.deepEqual(options.slice(0, 2), ['auto', language]);
    assert.deepEqual(options.slice(2), ['de', 'en', 'zh-Hant', 'zh-Hans'].filter(tag => tag !== language));
    assert.deepEqual(options.slice().sort(), ['auto', 'de', 'en', 'zh-Hans', 'zh-Hant']);
}
assert.equal(messages.genres('zh-Hant', 'Science Fiction / Adventure'), '科幻 / 冒險');
assert.equal(messages.genres('de', '科幻 / Guest category', [878, 999]), 'Science-Fiction / Guest category');
assert.equal(messages.genres('zh-Hans', '', [12]), '冒险');
assert.equal(messages.format('zh-Hans', 'Delete “%1”?', 'Settings %2'), '要删除“Settings %2”吗？');
assert.equal(messages.format('en', 'Folder'), 'Folder');
const warning = 'Deleting this app will also delete its data.';
assert.equal(messages.format('zh-Hant', warning, undefined, undefined, messages.chineseRegion('zh_Hant_TW', 'HK')), '刪除此App也會刪除其資料。');
assert.equal(messages.format('zh-Hant', warning, undefined, undefined, messages.chineseRegion('zh-HK', 'TW')), '刪除此App會同時刪除其資料。');
for (const [key, translations] of Object.entries(messages.entries)) {
    assert.equal(translations.length, 3, key);
    for (const value of translations) {
        assert(value.trim(), key);
        assert.deepEqual((value.match(/%[12]/g) || []).sort(), (key.match(/%[12]/g) || []).sort(), key);
    }
}
for (const file of fs.readdirSync(app, {recursive: true}).filter(name => name.endsWith('.qml'))) {
    const source = fs.readFileSync(path.join(app,file),'utf8');
    for (const match of source.matchAll(/Ui\.text\(("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')/g)) {
        const key = vm.runInNewContext(match[1]);
        assert(Object.hasOwn(messages.entries, key), file + ': ' + key);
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
