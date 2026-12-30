import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import "../../ui"

Item {
    id: library
    property var host
    property url directory
    property var download
    property var catalog: []
    property var thumbnailFiles: ({})
    property var requestedGroups: ({})
    property string pending: ''
    property string requestId: ''
    property string cancelling: ''
    property var queued: []
    property bool catalogLoading: false
    property bool rotationIdle: false
    property var automatic: ({})
    property bool automaticReady: false
    readonly property alias rotation: aerialRotation
    readonly property var frequencies: ['Never', 'Daily', 'Weekly', 'Monthly']
    readonly property string frequency: host && frequencies.indexOf(host.prefs.saverAerialFrequency) >= 0 ?
                                         host.prefs.saverAerialFrequency : 'Never'
    readonly property var hidden: host && host.prefs.saverHidden || []
    readonly property var jobs: pending ? [pending].concat(queued) : queued
    readonly property var downloads: {
        var cancellingActive = cancelling && cancelling === requestId;
        var ids = jobs.filter(function(id) {
            return /^[0-9a-f-]{36}$/i.test(id) && !(cancellingActive && id === pending);
        });
        var candidate = rotation.candidate;
        if (candidate && !installed[candidate] && ids.indexOf(candidate) < 0 &&
            !(cancellingActive && (pending === 'stage-' + candidate || pending.indexOf('publish-' + candidate) === 0)))
            ids.push(candidate);
        return ids;
    }
    readonly property bool deleting: jobs.some(function(id) { return id.indexOf('remove-') === 0; })
    readonly property var installed: {
        var files = {};
        Object.keys(automatic).forEach(function(id) {
            files[id] = {url: String(directory) + '/aerials/auto/' + id + '.mov', bytes: automatic[id], automatic: true};
        });
        for (var i = 0; i < movies.count; ++i) {
            var id = movies.get(i, 'fileBaseName');
            if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) continue;
            files[id] = {
                url: String(movies.get(i, 'fileURL')), bytes: movies.get(i, 'fileSize')
            };
        }
        return files;
    }
    readonly property real bytes: Object.keys(installed).reduce(function(sum, id) { return sum + installed[id].bytes; }, 0)
    readonly property var playable: Object.keys(installed).filter(function(id) {
        return hidden.indexOf(id) < 0 && !(pending.indexOf('publish-') === 0 && rotation.victim === id);
    }).map(function(id) { return installed[id].url; })

    signal changed()
    signal downloadFailed(string title)
    signal removalFailed(string id)
    onInstalledChanged: changed()
    onDownloadsChanged: changed()
    onDeletingChanged: changed()
    onCatalogChanged: changed()
    onHiddenChanged: changed()

    function entry(id) {
        return catalog.find(function(item) { return item.id === id; }) || {id: id, title: id, names: {}};
    }
    function title(item) {
        var names = item.names || {};
        return Ui.spaced(names[Ui.language] || names.en || item.title);
    }
    // A signed catalog owns the playlist and URLs. Fill missing translations by asset ID only.
    function supplementNames(items, bundled) {
        var byId = {};
        (bundled || []).forEach(function(item) { byId[item.id] = item.names; });
        items.forEach(function(item) {
            var defaults = byId[item.id];
            if (!defaults) return;
            var names = item.names || {};
            for (var tag in defaults)
                if (!names[tag]) names[tag] = defaults[tag];
            item.names = names;
        });
    }
    function thumbnail(id) { return thumbnailFiles[id] || ''; }
    function isIncluded(id) { return !!installed[id] && hidden.indexOf(id) < 0; }
    function toggleIncluded(id) {
        if (!installed[id]) return;
        var next = hidden.slice(), index = next.indexOf(id);
        if (index < 0) next.push(id);
        else next.splice(index, 1);
        host.setPref('saverHidden', next);
    }
    function read(url, done) {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            var data = null;
            try { data = JSON.parse(xhr.responseText); } catch (error) {}
            done(data);
        };
        xhr.open('GET', url);
        xhr.send();
    }
    property double catalogRevision: 0
    property double catalogReadAt: 0
    function loadCatalog() {
        if (catalogLoading) return;
        catalogLoading = true;
        catalogReadAt = Date.now();
        function bundled() {
            if (catalog.length) { catalogLoading = false; return; }
            read(Qt.resolvedUrl('catalog.json'), function(data) {
                catalogLoading = false;
                if (data) catalog = data;
            });
        }
        if (!directory || !host || !host.onTv || host.previewReturn) { bundled(); return; }
        read(String(directory) + '/resources.json?rev=' + Date.now(), function(doc) {
            if (!doc || doc.format !== 1 || doc.id !== "io.github.myhades.tvossuite.screensavers" ||
                    !Array.isArray(doc.aerials) || !doc.aerials.length) { bundled(); return; }
            if (doc.revision <= catalogRevision) { catalogLoading = false; return; }
            read(Qt.resolvedUrl('catalog.json'), function(data) {
                supplementNames(doc.aerials, data);
                catalogRevision = doc.revision;
                requestedGroups = {};
                catalog = doc.aerials;
                catalogLoading = false;
            });
        });
    }
    function refreshAutomatic() {
        if (!directory) return;
        var root = String(directory);
        read(root + '/aerials/rotation.json?rev=' + Date.now(), function(data) {
            if (root !== String(directory)) return;
            automatic = data || {};
            automaticReady = true;
        });
    }
    function notePlayback(url) {
        var id = String(url).split('/').pop().replace(/\.mov$/, '');
        if (!installed[id]) return;
        var history = Object.assign({}, host.prefs.saverAerialHistory || {});
        history[id] = Date.now();
        var keys = Object.keys(history).sort(function(a,b) { return history[b] - history[a]; });
        keys.slice(48).forEach(function(key) { delete history[key]; });
        host.setPref('saverAerialHistory', history);
    }
    onDirectoryChanged: {
        automaticReady = false;
        automatic = {};
        refreshAutomatic();
    }
    AerialRotation { id: aerialRotation; library: parent }
    function send(id, token, failed) {
        if (download) download(id, token);
        else host.call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: 'io.github.myhades.tvossuite', category: 'tvos-suite',
            settings: id === 'cancel' ? {aerialCancel: token} : {aerial: id + ':' + token}
        }, function(result) {
            if (failed && (!result || !result.returnValue)) failed();
        });
    }
    function thumbnails(group) {
        if (!group || requestedGroups[group]) return;
        requestedGroups[group] = true;
        send(group, String(Date.now()));
    }
    function fetch(id) {
        if (installed[id] || jobs.indexOf(id) >= 0 || deleting) return;
        enqueue(id);
    }
    function cancel(id) {
        queued = queued.filter(function(job) { return job !== id; });
        var auto = aerialRotation.candidate === id;
        if (pending === id || (auto && (pending === 'stage-' + id || pending.indexOf('publish-' + id) === 0))) {
            var token = requestId;
            if (cancelling === token) return;
            cancelling = token;
            send('cancel', token, function() { if (cancelling === token) cancelling = ''; });
        } else if (auto) {
            var staged = aerialRotation.staged;
            aerialRotation.endRound();
            if (staged) enqueue('discard-stage');
        }
    }
    function remove(id) {
        if (deleting) return;
        enqueue('remove-' + (id || 'all'));
    }
    function enqueue(job) {
        queued = queued.concat([job]);
        runNext();
    }
    function runNext() {
        if (pending || !queued.length) return;
        pending = queued[0];
        queued = queued.slice(1);
        var token = String(Math.max(Date.now(), Number(requestId) + 1));
        requestId = token;
        send(pending, token, function() { finish(token, 'failed'); });
    }
    function finish(token, state, nextAutomatic) {
        if (!pending || requestId !== token) return;
        var job = pending;
        var cancelled = cancelling === token;
        if (host && host.observer && /^(stage-)?[0-9a-f-]{36}$/i.test(job))
            host.observer.transferEnded("aerialDownload", {cancelled:cancelled,error:state==="failed" ? "other" : ""}, Number(token));
        cancelling = '';
        if (nextAutomatic) automatic = nextAutomatic;
        pending = '';
        if (cancelled && state === 'ready' && job.indexOf('stage-') === 0) enqueue('discard-stage');
        if (state === 'failed' && !cancelled) {
            if (job.indexOf('remove-') === 0) removalFailed(job.slice(7));
            else if (/^[0-9a-f-]{36}$/i.test(job)) downloadFailed(title(entry(job)));
        }
        aerialRotation.jobFinished(job, cancelled ? 'cancelled' : state);
        runNext();
    }
    Timer {
        interval: 1100; repeat: true; running: !!library.pending
        onTriggered: {
            var job = library.pending, token = library.requestId;
            if (Date.now() - Number(token) > 1800000) { library.finish(token, 'failed'); return; }
            library.read(String(library.directory) + '/aerials/' + job + '.json?rev=' + Date.now(), function(result) {
                if (result && result.request === token &&
                    (result.state === 'ready' || result.state === 'failed' || result.state === 'skipped' || result.state === 'cancelled'))
                    library.finish(token, result.state, result.automatic);
            });
        }
    }
    FolderListModel {
        id: thumbs
        folder: String(library.directory) + '/thumbnails'
        nameFilters: ['*.jpg', '*.png']; showDirs: false
        function refresh() {
            var files = {};
            for (var i = 0; i < count; ++i) files[get(i, 'fileBaseName')] = String(get(i, 'fileURL'));
            library.thumbnailFiles = files;
        }
        onCountChanged: Qt.callLater(refresh)
    }
    FolderListModel {
        id: movies
        folder: String(library.directory) + '/aerials'
        nameFilters: ['*.mov']; showDirs: false
    }
    FolderListModel {
        folder: String(library.directory) + '/aerials'
        nameFilters: ['.rotation-*.part']; showDirs: false; showHidden: true
        property string checkedFolder
        onStatusChanged: {
            if (status !== FolderListModel.Ready || checkedFolder === String(folder)) return;
            checkedFolder = String(folder);
            if (count && !aerialRotation.candidate) library.enqueue('discard-stage');
        }
    }
}
