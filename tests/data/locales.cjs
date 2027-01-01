const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = path.join(__dirname, '../../app');
function library(file, imports) {
    const source = fs.readFileSync(path.join(app, file), 'utf8');
    return vm.runInNewContext(source.replace(/^\.(pragma|import) .*$/gm, '') + ';this', imports);
}
const Data = library('locales/LocaleData.js', {
    Qt: {resolvedUrl: name => path.join(app, 'locales', name)},
    XMLHttpRequest: class {
        open(method, url) { this.url = url; }
        send() { this.responseText = fs.readFileSync(this.url, 'utf8'); }
    }
});
module.exports = {Data, localized: file => library(file, {Data})};
