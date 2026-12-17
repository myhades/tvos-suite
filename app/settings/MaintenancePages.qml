import QtQuick 2.9
import "../ui"
import "../data/Locale.js" as Locale

QtObject {
    id: pages
    property var host
    property var dialog
    readonly property bool demo: !!host.previewReturn
    property bool automatic: false
    property bool installed: demo
    property bool latestComponent: false
    property string backupName: ''
    property double lastCheck: 0
    property bool updated: false
    property string job: ''
    property int progress: 0
    property string availableVersion: ''
    property var transfer: null
    property bool polling: false
    property bool cancelRequested: false
    property Timer monitor: Timer {
        interval: 400
        repeat: true
        running: !!pages.transfer
        onTriggered: {
            if (pages.polling || !pages.transfer.token) return;
            pages.polling = true;
            pages.host.maintenanceRequest('info', {page:'transfer'}, function(reply) {
                pages.polling = false;
                if (!pages.transfer || !reply || reply.token !== pages.transfer.token) return;
                pages.progress = reply.progress;
                if (pages.cancelRequested && pages.progress < 100) {
                    pages.cancelRequested = false;
                    pages.host.maintenanceRequest('cancel-transfer', {transferToken:reply.token}, function(r) {
                        if (pages.transfer && pages.transfer.token === reply.token && (!r || r.error))
                            pages.cancelRequested = true;
                    });
                }
                pages.refresh();
            });
        }
    }

    property var device: ({})
    property int serial: 0

    function size(n) {
        if (typeof n !== 'number') return '—';
        if (n >= 1000000000) return (n/1000000000).toFixed(1)+' GB';
        if (n >= 1000000) return (n/1000000).toFixed(1)+' MB';
        return n ? Math.ceil(n/1000)+' KB' : '0 KB';
    }
    function loadInfo(page) {
        if (demo || job) return;
        if (page === 'speaker-component') latestComponent = false;
        var current = ++serial;
        host.maintenanceRequest('info', {page:page || 'maintenance'}, function(reply) {
            if (current !== serial || !reply || reply.error) return;
            device = Object.assign({}, device, reply);
            if (reply.hasOwnProperty('lastCheck')) lastCheck = reply.lastCheck;
            if (reply.hasOwnProperty('automatic')) automatic = reply.automatic;
            if (reply.hasOwnProperty('component')) installed = !!device.component;
            refresh();
        });
    }
    function execute(action, data) {
        if (job) return;
        if (demo) {
            if (action === 'export' || action === 'remove') run(action);
            else previewOnly();
            return;
        }
        ++serial;
        data = data || {};
        if (action === 'update' || action === 'download') {
            progress = 0;
            cancelRequested = false;
            transfer = data;
        }
        job = action;
        refresh();
        host.maintenanceRequest(action, data, function(reply) {
            transfer = null;
            job = '';
            if (reply && reply.cancelled) { refresh(); return; }
            if (reply && !reply.error) {
                if (action === 'auto-setting') automatic = reply.automatic;
                if (action === 'check') checkedRelease(reply);
                if (action === 'download') { installed = true; latestComponent = true; }
                if (action === 'clear') {
                    host.forgetMedia();
                    device.cache = reply.cache;
                }
                if (action === 'remove') { installed = false; latestComponent = false; }
                if (action === 'export') {
                    device.backups = reply.backups;
                    if (host.settingsOpenNow()) dialog.alert(Ui.text('Settings Exported'),
                        Ui.text('Backup saved to %1', '\n'+reply.path));
                }
            } else if (host.settingsOpenNow()) {
                dialog.alert(Ui.text('Unable to Complete Request'), Ui.text(
                    reply && reply.error === 'busy' ? 'Try again when the current task is complete.' :
                    action === 'import' ? 'Check the backup and password, then try again.' : 'Try again later.'));
            }
            refresh();
            loadInfo(action === 'check' || action === 'auto-setting' ? 'updates' : 'maintenance');
        });
    }
    function password(action, file) {
        if (job) return;
        if (action === 'import') {
            host.backupPassword(function(value) {
                if (value !== null) execute('import', {password:value, file:file});
            }, false, true);
            return;
        }
        job = 'export-password';
        refresh();
        function cancel() {
            job = '';
            refresh();
        }
        function afterNotice() {
            if (dialog.active || dialog.notices.length) return;
            dialog.activeChanged.disconnect(afterNotice);
            cancel();
        }
        host.backupPassword(function(value) {
            if (value === null) { cancel(); return; }
            host.backupPassword(function(repeated) {
                if (repeated === null) { cancel(); return; }
                if (repeated !== value) {
                    dialog.alert(Ui.text('Passwords Don’t Match'), Ui.text('No backup was created.'));
                    dialog.activeChanged.connect(afterNotice);
                    return;
                }
                // Hand off without refreshing an idle row between the two phases.
                job = '';
                execute('export', {password:value});
            }, true);
        });
    }
    function backupRows() {
        var list = demo ? [backupName || Ui.text('Living Room')] : (device.backups || []);
        if (!list.length) return [info('No Backups', '', Ui.text('Backups'))];
        return list.map(function(name, i) {
            return {group:i ? '' : Ui.text('Backups'), label:name, readOnly:!!job,
                value:demo && !backupName ? Ui.text('Yesterday') : '',
                act:function(){ask(Ui.text('Import Settings?'),Ui.text('Your current settings and Home Assistant pairing will be replaced.'),
                                    Ui.text('Import Settings'),true,function(){password('import',name);});}};
        });
    }
    function refresh() {
        if (host.settingsOpenNow()) host.refreshSettings();
    }
    function ask(title, body, button, destructive, accept) {
        dialog.prepare(title, body, button, destructive ? 'destructive' : 'normal', accept);
        dialog.present(false);
    }
    function previewOnly() {
        dialog.alert(Ui.text('Preview'), Ui.text('No changes were made to this device.'));
    }
    function run(action) {
        if (!demo) {
            if (!action) { cancelRequested = true; return; }
            execute(action, action === 'update' ? {version:availableVersion} : {});
            return;
        }
        progress = 0;
        job = action;
        if (job) timer.restart(); else timer.stop();
        refresh();
    }
    property Timer timer: Timer {
        interval: 100; repeat: true
        onTriggered: {
            pages.progress += pages.job === 'check' ? 8 : pages.job === 'download' || pages.job === 'update' ? 2 : 5;
            if (pages.progress < 100) return;
            stop();
            var action = pages.job;
            pages.job = '';
            if (action === 'check') pages.checkedRelease({
                version: pages.updated ? '' : '0.1.1', build: pages.host.previewBuild, lastCheck: Date.now() / 1000
            });
            if (action === 'update') pages.updated = true;
            if (action === 'download' || action === 'remove') pages.installed = action === 'download';
            if (action === 'download') pages.latestComponent = true;
            pages.refresh();
            if (action === 'export') {
                pages.backupName = 'tvOS-Suite-' + Qt.formatDateTime(new Date(), 'yyyyMMdd-HHmmss') + '.tvossuite';
                pages.dialog.alert(Ui.text('Settings Exported'),
                    Ui.text('Backup saved to %1', '\n/media/internal/Backups/' + pages.backupName));
            }
        }
    }
    function percent() { return Ui.text('%1% complete', Math.min(100, pages.progress)); }
    function info(label, value, group) {
        return { label: Ui.text(label), value: value, readOnly: true, plain: true, group: group || '' };
    }
    function version() { return updated ? '0.1.1' : demo ? host.version : device.version || '—'; }
    function build() { return updated ? '' : demo ? host.previewBuild : device.build; }
    function releaseLabel(number, revision) {
        return number + (revision && revision !== '—' ? ' (' + revision + ')' : '');
    }
    function checkNote() {
        if (!lastCheck) return Ui.text('Last check: Never');
        var date = new Date(lastCheck * 1000);
        var locale = Qt.locale(host.localeOptions().language.replace('-', '_'));
        var pattern = Ui.language === 'de' ? 'd. MMMM yyyy' :
                      Ui.language.indexOf('zh') === 0 ? 'yyyy年M月d日' : 'MMMM d, yyyy';
        var clock = Locale.use12Hour(host.prefs, host.tvTimeFormat) ? 'h:mm:ss AP' : 'HH:mm:ss';
        return Ui.text('Last check: %1 at %2', date.toLocaleDateString(locale, pattern),
                       date.toLocaleTimeString(locale, clock));
    }
    function versionNote() {
        return 'tvOS Suite ' + releaseLabel(version(), build()) + '\n' + checkNote();
    }
    function checkedRelease(reply) {
        lastCheck = reply.lastCheck;
        availableVersion = reply.version;
        if (host.currentSettingsPage !== 'updates' || dialog.active) return;
        if (!availableVersion) {
            dialog.alert(Ui.text('Software Updates'), Ui.text('tvOS Suite is up to date.'));
            return;
        }
        var release = releaseLabel(availableVersion, reply.build);
        var question = reply.queued ? 'An update to %1 is ready. Do you want to install it now?' :
                       'An update is available to %1. Do you want to download and install it now?';
        dialog.presentActions(Ui.text('tvOS Suite Update'),
            Ui.text(question, release) + '\n\n' +
            Ui.text('This update may take some time. The launcher will restart automatically to complete the installation.'),
            [{label:Ui.text(reply.queued ? 'Install' : 'Download and Install'), role:'normal',
              act:function(){run('update');}}],
            {dismissLabel:Ui.text('Update Later'), dismissRole:'normal', focusFirst:true});
    }
    readonly property string projectUrl: 'github.com/myhades/tvos-suite'
    function showHelp() { showProject('Help'); }
    function showProject(title) {
        dialog.alert(Ui.text(title || 'Project'), Ui.text('For more information, visit') + '\n' + projectUrl);
    }
    function about() {
        return { title: Ui.text('About'), rows: [
            {group: 'tvOS Suite', label: Ui.text('Project'), value: 'myhades/tvos-suite', disclosure: true,
             act: showProject},
            info('Version', version()),
            info('Build', build() || '—'),
            info('Name', demo ? Ui.text('Living Room') : device.name || '—', Ui.text('Device')),
            info('Model', demo ? 'LG OLED C5' : device.model || '—'),
            info('webOS', demo ? '26' : device.os || '—'),
            info('Available', demo ? '2.4 GB' : size(device.free))
        ] };
    }
    function updates() {
        var checking = job === 'check', loading = job === 'update';
        return {title: Ui.text('Software Updates'), rows:[
            {label: Ui.text(loading && progress < 100 ? 'Cancel Download' : 'Update Software'),
             busy: checking, readOnly: !!job && (!loading || progress >= 100),
             value: loading ? percent : '',
             note: versionNote(),
             act: function() { run(loading ? '' : 'check'); }},
            {label: Ui.text('Automatically Update'), value: host.onOff(automatic), readOnly: !!job,
             note: Ui.text('tvOS Suite can automatically install new updates when they’re available.'),
             act:function(){ if (demo) {automatic = !automatic; refresh();} else execute('auto-setting', {enabled:!automatic}); }}
        ]};
    }
    function speaker() {
        var loading = job === 'download', removing = job === 'remove';
        return {title:Ui.text('AirPlay Speakers'), rows:[
            {label:Ui.text(loading && progress < 100 ? 'Cancel Download' : installed ? 'Update Component' : 'Download Component'),
             hidden:installed && (latestComponent || (!demo && !device.managed)) && !loading, readOnly:!!job && (!loading || progress >= 100),
             act:function(){run(loading ? '' : 'download');}},
            {label:Ui.text('Delete Component'), hidden:!installed || loading || (!demo && !device.managed),
             destructive:true, busy:removing, readOnly:!!job,
             act:function(){
                 ask(Ui.text('Delete “%1”?', Ui.text('AirPlay Speakers')),
                     Ui.text('You won’t be able to play audio on AirPlay speakers until you download this component again.'),
                     Ui.text('Delete'), true, function(){execute('remove');});
             }},
            {group:Ui.text('Information'), label:Ui.text('Status'), plain:true, readOnly:true, busy:loading,
             value:loading ? percent : Ui.text(installed ? 'Installed' : 'Not Installed')},
            {label:Ui.text('Version'), plain:true, readOnly:true, value:!demo ? (device.component || '—') : installed && !latestComponent ? '1.0' : '1.1'},
            {label:Ui.text('Size'), plain:true, readOnly:true, value:demo ? '86.4 MB' : size(device.bytes)}
        ]};
    }
    function resetOptions() {
        dialog.presentActions(Ui.text('Reset'),
            Ui.text('Select Restore System Home to open the system Home Screen with the Home button. tvOS Suite will remain installed.') + '\n\n' +
            Ui.text('Select Reset All Settings to restore the default Home Screen layout and preferences.'),
            [{label:Ui.text('Restore System Home'), role:'destructive', act:function(){execute('restore');}},
             {label:Ui.text('Reset All Settings'), role:'destructive', act:function(){execute('reset');}}]);
    }
    function maintenance() {
        return {title:Ui.text('Manage Launcher'),rows:[
            {group:Ui.text('Optional Components'),label:Ui.text('AirPlay Speakers'),page:'speaker-component',
             value:installed ? (demo ? '86.4 MB' : size(device.bytes)) : '',note:Ui.text('Play TV audio on one or more AirPlay speakers.')},
            {group:Ui.text('Data'),label:Ui.text('Clear Cache'),value:job==='clear' ? '' : demo ? '384 MB' : size(device.cache),busy:job==='clear',readOnly:!!job,
             act:function(){ask(Ui.text('Clear Cache?'),Ui.text('This clears automatic aerials and cached media, including posters. Manual downloads and optional components will be kept.'),
                                Ui.text('Clear Cache'),true,function(){execute('clear');});}},
            {label:Ui.text('Export Settings'),busy:job==='export' || job==='export-password',readOnly:!!job,
             note:Ui.text('Save your Home Screen layout, preferences and Home Assistant pairing in an encrypted backup.'),
             act:function(){password('export');}},
            {label:Ui.text('Import Settings'),page:'backups',readOnly:!!job},
            {group:Ui.text('Uninstall'),label:Ui.text('Uninstall tvOS Suite'), destructive:true, readOnly:!!job,
             act:function(){ask(Ui.text('Uninstall tvOS Suite?'),
                 Ui.text('This will restore the system Home Screen and permanently delete all tvOS Suite data, including settings, pairings and downloads. Your backups will be kept.'),
                 Ui.text('Uninstall'),true,function(){execute('uninstall');});}}
        ]};
    }
    function pageFor(id) {
        switch(id) {
        case 'about': return about();
        case 'updates': return updates();
        case 'speaker-component': return speaker();
        case 'maintenance': return maintenance();
        case 'backups': return {title:Ui.text('Import Settings'),rows:backupRows()};
        }
        return null;
    }
}
