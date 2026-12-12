// Run the same QML matcher and presentation limits when building an offline desktop snapshot.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function library(name, imports = {}) {
    const code = fs.readFileSync(path.join(__dirname, '../../app/data', name + '.js'), 'utf8');
    return vm.runInNewContext(code.replace(/^\.(pragma|import).*$/gm, '') + '\nthis', imports);
}

async function main() {
    const {doc, key, language, region, prefs} = JSON.parse(fs.readFileSync(0, 'utf8'));
    const tmdb = library('Tmdb'), shelf = library('TopShelf');
    const locale = library('Locale', {Messages:library('Messages'), Regions:library('Regions')});
    const lang = locale.options(prefs, region, language).language;
    async function read(url, cb) {
        let data = null;
        try {
            const response = await fetch(url, {signal:AbortSignal.timeout(12000)});
            if (response.ok) data = await response.json();
        } catch (_) {}
        cb(data);
    }
    await Promise.all(Object.entries(doc.apps).map(async ([id, feed]) => {
        if (!shelf.filmFeed(feed,id)) return;
        feed.matchLanguage = lang;
        const processed = new Set(), matched = {};
        while (true) {
            const view = shelf.project(feed,10,matched,{},id,lang);
            const job = view.candidates.find(c => !processed.has(c.key));
            if (!job) break;
            processed.add(job.key);
            const art = await new Promise(resolve => tmdb.artworkFor(key,job.item,lang,resolve,read));
            if (art === null) throw new Error('TMDB unavailable. Existing snapshot retained.');
            matched[job.key] = art;
        }
        for (const group of feed.sections || [feed]) {
            for (const item of group.items) {
                const m = matched[shelf.matchKey(item,id)];
                if (m && m.tmdbId) item.tmdbMatch = m;
            }
        }
    }));
    process.stdout.write(JSON.stringify(doc));
}

main().catch(err => { console.error(err.message); process.exitCode = 1; });
