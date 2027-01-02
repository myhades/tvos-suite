import QtQuick 2.9
import "../ui"
import "../data/Catalog.js" as Catalog
import "../data/Store.js" as Store
import "../data/Locale.js" as Locale

QtObject {
    id: pages
    property var host
    property var dialog
    readonly property bool demo: !!host.previewReturn
    property bool automatic: !!(host && host.previewAdapter && host.previewAdapter.automatic)
    property bool beta: false
    property bool savingBeta: false
    property bool demoHome: !host || !host.previewAdapter || host.previewAdapter.useHome
    // The system Home subscription is independent of our own authority to manage Home.
    readonly property bool chooserSelected: !!host && host.homeChooserInstalled &&
        (host.previewAdapter ? host.previewAdapter.chooserSelected : !!host.luna && host.luna.selectedHome === host.appId)
    onChooserSelectedChanged: if (host && host.currentSettingsPage === "maintenance") refresh()
    property bool installed: demo
    property bool latestComponent: false
    property string backupName: ''
    property double lastCheck: 0
    property string installedDemoVersion: ''
    property string job: ''
    readonly property bool resetting: job === 'restore' || job === 'reset' || job === 'install-update' || job === 'restart-launcher'
    property bool covered: false
    property SoftwareUpdate software: SoftwareUpdate { pages: pages }

    // Wait for a definite platform reply. An empty startup snapshot is not an uninstall.
    readonly property var chooserInstalled: host && host.sessionReady ? host.homeChooserState : undefined
    property bool chooserPending: false
    onChooserInstalledChanged: {
        if (chooserInstalled === undefined) return;
        var seen = Store.get("homeChooserSeen", false);
        chooserPending = chooserInstalled && !seen;
        if (!chooserInstalled && seen) Store.set("homeChooserSeen", false);
    }

    // Both notices can arrive while Home is in the background. A return must
    // stay uninterrupted for one second. Never cover another dialog.
    property Timer homePrompt: Timer {
        readonly property bool pending: pages.chooserPending || pages.software.pendingOffer
        readonly property bool atHome: !!pages.host && pages.host.canShowHomePrompt
        readonly property bool available: pending && atHome && !pages.job && !pages.dialog.active &&
                                          !pages.dialog.notices.length
        property bool returning: false
        onPendingChanged: returning = pending && !atHome
        onAtHomeChanged: if (!atHome && pending) returning = true
        onAvailableChanged: if (available && !returning) Qt.callLater(offer)
        interval: 1000
        running: available && returning
        onTriggered: offer()
        function offer() {
            if (!available) return;
            if (!pages.chooserPending) {
                pages.software.showReady();
                return;
            }
            var alert = pages.dialog;
            alert.prepare(Ui.text("Using Home Chooser"),
                          Ui.text("Home Chooser is installed. tvOS Suite has turned off its Home Screen and remote button overrides."),
                          Ui.text("OK"), "notice", null);
            alert.keepHomeStatus = true;
            alert.present(false);
            pages.chooserPending = false;
            Store.set("homeChooserSeen", true);
        }
    }
    property int progress: 0
    property string availableVersion: ''
    property string availableBuild: ''
    property var transfer: null
    property bool polling: false
    property bool cancelRequested: false
    property Timer monitor: Timer {
        interval: 400
        repeat: true
        running: !!pages.transfer && pages.job === 'download'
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
    property string readingPage: ""
    property string failedPage: ""

    function size(n) {
        if (typeof n !== 'number') return '—';
        if (n >= 1000000000) return (n/1000000000).toFixed(1)+' GB';
        if (n >= 1000000) return (n/1000000).toFixed(1)+' MB';
        return n ? Math.ceil(n/1000)+' KB' : '0 KB';
    }
    function loadInfo(page) {
        if (demo && page === "backups") { refresh(); return; }
        if (demo || job || !/^(about|maintenance|backups|airplay-home|speaker-component|updates)$/.test(page)) return;
        var current = ++serial;
        readingPage = page;
        failedPage = "";
        host.maintenanceRequest('info', {page:page}, function(reply) {
            if (current !== serial) return;
            readingPage = "";
            if (!reply || reply.error ||
                    (page === "updates" && (typeof reply.beta !== "boolean" || typeof reply.automatic !== "boolean"))) {
                failedPage = page;
                refresh();
                return;
            }
            device = Object.assign({}, device, reply);
            if (reply.hasOwnProperty('lastCheck')) lastCheck = reply.lastCheck;
            if (reply.hasOwnProperty('automatic')) automatic = reply.automatic;
            if (reply.hasOwnProperty('beta') && !savingBeta) beta = reply.beta;
            if (reply.hasOwnProperty('component')) installed = !!device.component;
            if (reply.hasOwnProperty('latestComponent')) latestComponent = !!device.latestComponent;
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
        readingPage = "";
        data = data || {};
        if (action === 'update' || action === 'download') {
            progress = 0;
            cancelRequested = false;
            transfer = data;
        }
        job = action;
        refresh();
        host.maintenanceRequest(action, data, function(reply) {
            if (host.observer && (action === 'update' || action === 'download'))
                host.observer.transferEnded(action === 'update' ? 'softwareDownload' : 'componentDownload',reply);
            transfer = null;
            job = '';
            if (action === 'update') {
                software.cancelling = false;
                if (reply && reply.queued) software.finish(reply);
            }
            if (reply && reply.cancelled) { software.transfer = null; refresh(); return; }
            if (reply && !reply.error) {
                if (action === 'set-home' || action === 'repair-services') {
                    device = Object.assign({}, device, {defaultHome:reply.defaultHome});
                    if (action === 'set-home' && reply.defaultHome)
                        host.remote.configureButton('home','enabled',true);
                }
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
                        Ui.text('Use File Sharing to download your backup from the “backups” folder.%1', '\n'+reply.path.split('/').pop()));
                }
            } else if (action === 'set-home' && reply && reply.error === 'home-chooser') {
                homeChooserAlert();
            } else if (host.settingsOpenNow()) {
                dialog.alert(Ui.text('Unable to Complete Request'), Ui.text(
                    reply && reply.error === 'storage' ? 'There is not enough storage for this backup.' :
                    reply && reply.error === 'busy' ? 'Try again when the current task is complete.' :
                    action === 'import' ? 'Check the backup and password, then try again.' : 'Try again later.'));
            }
            refresh();
            if (host.settingsOpenNow()) loadInfo(host.currentSettingsPage);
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
        var list = demo ? host.previewAdapter.backups() : (device.backups || []);
        if (demo && backupName) list.unshift(backupName);
        if (!list.length) return [info('No Backups', '', Ui.text('Backups'))];
        return list.map(function(name, i) {
            return {group:i ? '' : Ui.text('Backups'), label:name, restriction:'import', readOnly:!!job,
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
    function homeChooserAlert() {
        if (host.settingsOpenNow())
            dialog.alert(Ui.text('Choose Your Home Screen in Home Chooser'),
                         Ui.text('Open Home Chooser and select tvOS Suite. To manage your Home Screen here, remove Home Chooser.'));
    }
    function previewOnly() {
        dialog.alert(Ui.text('Preview'), Ui.text('No changes were made.'));
    }
    function run(action) {
        if (!demo) {
            if (!action) { cancelRequested = true; return; }
            execute(action, action === 'update' ? {version:availableVersion,build:availableBuild} : {});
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
            if (pages.job === 'update') {
                pages.software.demoProgress++;
                if (pages.software.demoProgress < 100) return;
            } else pages.progress += pages.job === 'check' ? 8 : pages.job === 'download' ? 2 : 5;
            if (pages.job !== 'update' && pages.progress < 100) return;
            stop();
            var action = pages.job;
            pages.job = '';
            if (action === 'check') pages.checkedRelease({
                version: pages.demoVersion, build: pages.host.previewBuild, lastCheck: Date.now() / 1000
            });
            if (action === 'update') pages.software.finish({version:pages.availableVersion,
                build:pages.host.previewBuild, queued:true, automatic:pages.automatic});
            if (action === 'set-home') {
                if (pages.host.homeChooserInstalled) pages.homeChooserAlert();
                else {
                    pages.demoHome = true;
                    pages.host.remote.configureButton('home','enabled',true);
                }
            }
            if (action === 'download' || action === 'remove') pages.installed = action === 'download';
            if (action === 'download') pages.latestComponent = true;
            pages.refresh();
            if (action === 'export') {
                pages.backupName = 'tvOS-Suite-' + Qt.formatDateTime(new Date(), 'yyyyMMdd-HHmmss') + '.tvossuite';
                pages.dialog.alert(Ui.text('Settings Exported'),
                    Ui.text('Use File Sharing to download your backup from the “backups” folder.%1', '\n' + pages.backupName));
            }
        }
    }
    function percent() { return Ui.text('%1% complete', Math.min(100, pages.progress)); }
    function info(label, value, group) {
        return { label: Ui.text(label), value: value, readOnly: true, plain: true, group: group || '' };
    }
    readonly property string demoVersion: {
        if (!demo) return '';
        var next = host.version.replace(/\d+$/,function(n){return Number(n)+(beta ? 2 : 1);});
        return installedDemoVersion && (!beta || installedDemoVersion === next) ? '' : next;
    }
    function version() { return demo ? installedDemoVersion || host.version : device.version || '—'; }
    function build() { return installedDemoVersion ? '' : demo ? host.previewBuild : device.build; }
    function releaseLabel(number, revision, stage) {
        var match = /^(beta|rc)\.(\d+)$/.exec(stage || '');
        if (match) number += (match[1] === 'rc' ? ' RC ' : ' Beta ') + match[2];
        var shortId = /^([a-f0-9]{7})[a-f0-9]{3}-[a-f0-9]{12}$/.exec(revision || '');
        return number + (revision && revision !== '—' ? ' (' + (shortId ? shortId[1] : revision) + ')' : '');
    }
    function checkNote() {
        if (!lastCheck) return Ui.text('Last check: Never');
        var date = new Date(lastCheck * 1000);
        var locale = Qt.locale(host.localeOptions().language.replace('-', '_'));
        var pattern = Ui.language === 'de' ? 'd. MMMM yyyy' :
                      Ui.language === 'fr' ? 'd MMMM yyyy' :
                      Ui.language === 'es' ? "d 'de' MMMM 'de' yyyy" :
                      Ui.language === 'ja' || Ui.language.indexOf('zh') === 0 ? 'yyyy年M月d日' : 'MMMM d, yyyy';
        var clock = Locale.use12Hour(host.prefs, host.tvTimeFormat) ? 'h:mm:ss AP' : 'HH:mm:ss';
        return Ui.text('Last check: %1 at %2', date.toLocaleDateString(locale, pattern),
                       date.toLocaleTimeString(locale, clock));
    }
    function versionNote() {
        return 'tvOS Suite ' + releaseLabel(version(), build(), demo ? "" : device.prerelease) + '\n' + checkNote();
    }
    function checkedRelease(reply) {
        lastCheck = reply.lastCheck;
        availableVersion = reply.version;
        availableBuild = reply.build || '';
        if (reply.queued) {
            software.finish(reply);
            if (host.currentSettingsPage === 'updates') software.showReady();
            return;
        }
        if (host.currentSettingsPage !== 'updates' || dialog.active) return;
        if (!availableVersion) {
            dialog.alert(Ui.text('Software Updates'), Ui.text('tvOS Suite is up to date.'));
            return;
        }
        var release = releaseLabel(availableVersion, reply.build, reply.prerelease);
        dialog.presentActions(Ui.text('tvOS Suite Update'),
            Ui.text('An update is available to %1. Do you want to download and install it now?', release) + '\n\n' +
            Ui.text('tvOS Suite will restart automatically to finish installing the update. This may take some time.'),
            [{label:Ui.text('Download and Install'), role:'normal', act:function(){software.start();}}],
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
            info('Version', releaseLabel(version(), '', demo ? '' : device.prerelease)),
            info('Build', build() || '—'),
            info('Name', demo ? Ui.text('Living Room') : device.name || '—', Ui.text('Device')),
            info('Model', demo ? 'LG OLED C5' : device.model || '—'),
            info('webOS', demo ? '26' : device.os || '—'),
            info('Available', demo ? '2.4 GB' : size(device.free))
        ] };
    }
    function toggleBeta() {
        if (savingBeta) return;
        if (demo) { beta = !beta; refresh(); return; }
        savingBeta = true;
        host.maintenanceRequest('beta-setting', {enabled:!beta}, function(reply) {
            savingBeta = false;
            if (reply && typeof reply.beta === 'boolean') beta = reply.beta;
            else if (host.settingsOpenNow())
                dialog.alert(Ui.text('Unable to Complete Request'), Ui.text('Try again later.'));
            refresh();
        });
    }
    function updates() {
        var waiting = !demo && (readingPage === "updates" || typeof device.beta !== "boolean");
        var check = software.row();
        if (waiting && !software.downloading) { check.readOnly=true; check.note=""; }
        return {title: Ui.text('Software Updates'), rows:[
            check,
            {label: Ui.text('Automatically Update'), value: waiting ? '—' : host.onOff(automatic), readOnly: waiting || !!job || software.downloading,
             note: Ui.text('tvOS Suite can automatically install new updates when they’re available.'),
             act:function(){ if (demo) {automatic = !automatic; refresh();} else execute('auto-setting', {enabled:!automatic}); }},
            {label:Ui.text('Beta Updates'), value:waiting ? '—' : host.onOff(beta), readOnly:waiting || savingBeta, act:toggleBeta}
        ]};
    }
    function speaker() {
        var loading = job === 'download', removing = job === 'remove';
        return {title:Ui.text('AirPlay Speakers'), rows:[
            {label:Ui.text(loading && progress < 100 ? 'Cancel Download' : installed ? 'Update Component' : 'Download Component'),
             hidden:installed && latestComponent && !loading, readOnly:!!job && (!loading || progress >= 100),
             act:function(){run(loading ? '' : 'download');}},
            {label:Ui.text('Delete Component'), hidden:loading || (demo ? !installed : !device.managed),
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
        if (host.homeChooserInstalled) {
            confirmReset("reset");
            return;
        }
        dialog.presentActions(Ui.text('Reset'),
            Ui.text('Select Restore System Home Screen to return to the system Home Screen and restore the default behavior of your remote. Your data will be kept.') + '\n\n' +
            Ui.text('Select Reset All Settings to restore tvOS Suite to factory settings and erase all settings and information. You’ll need to set up tvOS Suite again.'),
            [{label:Ui.text('Restore System Home Screen'), role:'destructive', act:function(){confirmReset('restore');}},
             {label:Ui.text('Reset All Settings'), role:'destructive', act:function(){confirmReset('reset');}}]);
    }
    function confirmReset(action) {
        var restore = action === 'restore';
        var label = restore ? Ui.text('Restore System Home Screen') : Ui.text('Reset All Settings');
        var body = restore
            ? Ui.text('Are you sure you want to restore the system Home Screen and the default behavior of your remote? Your data will be kept.')
            : Ui.text('Are you sure you want to restore tvOS Suite to factory settings and erase all settings and information? You’ll need to set up tvOS Suite again.');
        dialog.presentActions(label, body, [{label:label, role:'destructive', act:function() { beginOperation(action); }}]);
    }
    function beginOperation(action) {
        if (job) return;
        ++serial;
        readingPage = "";
        job = action;
    }
    property Timer operationDelay: Timer {
        interval: pages.job === 'restart-launcher' ? 1 : 1000
        running: pages.resetting && !pages.covered && !pages.dialog.active
        onTriggered: {
            pages.covered = true;
            if (pages.demo) { previewReset.start(); return; }
            var request = {};
            if (pages.job === 'install-update') {
                if (!pages.software.ready) { pages.resetFailed(); return; }
                request = {version:pages.software.ready.version, build:pages.software.ready.build,
                           enableAutomatic:pages.software.enabling};
            }
            pages.host.maintenanceRequest(pages.job, request, function(reply) {
                if (!reply || reply.error) pages.resetFailed();
            });
        }
    }
    property Timer previewReset: Timer {
        interval: 2000
        onTriggered: {
            if (pages.job === 'restart-launcher') { pages.host.previewReloadRequested(); return; }
            if (pages.job !== 'install-update') { pages.host.previewResetRequested(pages.job); return; }
            pages.installedDemoVersion = pages.software.ready.version;
            pages.automatic = pages.automatic || pages.software.enabling;
            pages.software.ready = null;
            pages.host.previewUpdateRestart();
            pages.job = '';
            pages.covered = false;
        }
    }
    function resetFailed() {
        var restart = job === 'restart-launcher';
        job = '';
        covered = false;
        dialog.alert(restart ? Ui.text('Unable to Restart Launcher') : Ui.text('Unable to Complete Request'), Ui.text('Try again later.'));
    }
    function speakerRow() {
        return {group:Ui.text('Optional Components'),label:Ui.text('AirPlay Speakers'),page:'speaker-component',
             value:!demo && (failedPage==='airplay-home' || readingPage==='airplay-home') ? '—' : installed ? (demo ? '86.4 MB' : size(device.bytes)) : '',note:Ui.text('Play TV audio on one or more AirPlay speakers.')};
    }
    property var sharing: ({})
    property bool sharingUnlocked: false
    function lockSharing() {
        if (!sharingUnlocked) return;
        sharingUnlocked = false;
        if (host.currentSettingsPage === "maintenance") refresh();
    }
    function selectSharing() {
        // With sharing already on, the first verified press reveals its details.
        var reveal = sharing.url && host.access.blocked("launcher") && !sharingUnlocked;
        sharingUnlocked = host.access.blocked("launcher");
        if (reveal) refresh();
        else readSharing(true);
    }
    property bool changingSharing: false
    property int sharingRequest: 0
    property Timer sharingExpiry: Timer {
        onTriggered: pages.readSharing()
    }
    function readSharing(toggle) {
        if (changingSharing) return;
        var request = ++sharingRequest;
        changingSharing = !!toggle;
        if (toggle) refresh();
        host.fileSharing(toggle ? {enabled: !sharing.url} : {}, function(reply) {
            if (request !== sharingRequest) return;
            changingSharing = false;
            sharingExpiry.stop();
            if (reply) sharing = reply;
            if (!reply || !sharing.url) sharingUnlocked = false;
            if (!reply && toggle && host.currentSettingsPage === "maintenance")
                dialog.alert(Ui.text("Unable to Complete Request"), Ui.text("Try again later."));
            if (sharing.url && host.currentSettingsPage === "maintenance") {
                sharingExpiry.interval = (reply ? reply.remaining : 15) * 1000;
                sharingExpiry.start();
            }
            if (host.currentSettingsPage === "maintenance") refresh();
        });
    }
    function maintenance() {
        var unknown = !demo && (readingPage==="maintenance" || failedPage==="maintenance");
        var canSelect = host.homeChooserInstalled ? !chooserSelected : !unknown &&
            host.supports("home") && host.homeSelection !== true && (demo || device.defaultHome !== undefined);
        return {title:Ui.text('Manage Launcher'),rows:[
            {group:Ui.text('Data'),label:Ui.text('File Sharing'), value:host.onOff(!!sharing.url), restriction:sharingUnlocked ? '' : 'launcher',
             busy:changingSharing, readOnly:!!job || changingSharing,
             note:sharing.url && !sharingUnlocked && host.access.blocked("launcher") ?
                 Ui.text("Enter your passcode to view the File Sharing address and password.") :
                 sharing.url ? Ui.text('Open this address in a browser on the same network.') + '\n' +
                 sharing.url + '\n' + Ui.text('Password: %1', sharing.code) :
                 Ui.text('Access your tvOS Suite files from a browser on a trusted local network. File Sharing turns off after 15 minutes of inactivity.'),
             act:selectSharing},
            {label:Ui.text('Clear Cache'),value:job==='clear' ? '' : demo ? '384 MB' : unknown ? '—' : size(device.cache),busy:job==='clear',readOnly:!!job,
             act:function(){ask(Ui.text('Clear Cache?'),Ui.text('This removes automatically downloaded aerials and cached media, including posters. Your manual downloads and optional components will be kept.'),
                                Ui.text('Clear Cache'),true,function(){execute('clear');});}},
            {label:Ui.text('Export Settings'),restriction:'launcher',busy:job==='export' || job==='export-password',readOnly:!!job,
             note:Ui.text('Back up your Home Screen layout, preferences and Home Assistant pairing.'),
             act:function(){password('export');}},
            {label:Ui.text('Import Settings'),page:'backups',readOnly:!!job},
            {group:Ui.text('Maintenance'),label:Ui.text('Repair Services'),restriction:'launcher',busy:job==='repair-services',readOnly:!!job,
             act:function(){ask(Ui.text('Repair Services?'),
                 Ui.text('This will restore the services and system settings required by tvOS Suite. Your data will be kept.'),
                 Ui.text('Repair'),false,function(){run('repair-services');});}},
            {label:Ui.text('Set as Default Home Screen'),restriction:'launcher',busy:job==='set-home',readOnly:!!job || !canSelect,dimmed:!canSelect,
             note:chooserSelected ? Ui.text('Home Chooser has set tvOS Suite as your default Home Screen. This option is unavailable.') : '',
             act:function(){if (canSelect) ask(Ui.text('Use tvOS Suite as Your Default Home Screen?'),
                 Ui.text('Press the Home button to open tvOS Suite. You can also customize your remote in Settings.'),
                 Ui.text('Set as Default'),false,function(){run('set-home');});}},
            {group:Ui.text('Uninstall'),label:Ui.text('Uninstall tvOS Suite'), restriction:'uninstall', destructive:true, readOnly:!!job,
             act:function(){ask(Ui.text('Uninstall tvOS Suite?'),
                 Ui.text('This will restore the system Home Screen and permanently delete all tvOS Suite data, including settings, pairings and downloads. Your backups will be kept.'),
                 Ui.text('Uninstall'),true,function(){execute('uninstall');});}}
        ]};
    }
    function pageFor(id) {
        if (!demo && id !== "maintenance" && (failedPage === id || (readingPage === id && id !== "updates"))) {
            var title = {about:"About", updates:"Software Updates", "speaker-component":"AirPlay Speakers", backups:"Import Settings"}[id];
            var failed = failedPage === id;
            return {title:Ui.text(title),rows:[{
                label:Ui.text(failed ? "Try Again" : "Loading…"), busy:!failed, readOnly:!failed,
                note:failed ? Ui.text("Unable to Complete Request") : "",
                act:function(){loadInfo(id); refresh();}
            }]};
        }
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
