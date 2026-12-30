// Exercise the instance scripts rather than the QML forwarding methods.
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '../app/shell');
const session = fs.readFileSync(path.join(root, 'LauncherSession.qml'), 'utf8');
const scripts = Array.from(session.matchAll(/^import "(\.\.\/home\/\w+\.js)" as /gm),
    ([, file]) => fs.readFileSync(path.join(root, file), 'utf8'));
module.exports = [...scripts, session].join('\n');
