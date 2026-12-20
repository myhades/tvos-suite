import QtQuick 2.9
import "../ui"

Item {
    property var host
    property var client
    property bool settingsOpen
    readonly property bool onTv: !!host && host.onTv
    readonly property bool previewReturn: !!host && !!host.previewReturn
    readonly property string companionAddress: host ? host.companionAddress : ""
    readonly property string appId: host ? host.appId : ""
    readonly property var companionSettings: host ? host.companionSettings : ({})
    function call(uri, data, done) { host.call(uri, data, done); }
    function refreshSettings() { host.refreshSettings(); }

    readonly property bool reloadingLauncher: reloadTimeout.running
    Timer {
        id: reloadTimeout; interval: 8000
        onTriggered: {
            if (settingsOpen) Qt.callLater(function() { if (settingsOpen) host.refreshSettings(); });
            host.reportFailure(Ui.text('Unable to Restart Launcher'), {errorText:'timeout'});
        }
    }
    function maintenanceRequest(action, data, done) {
        if (!onTv || previewReturn || !companionAddress) { done(null); return; }
        var path = '/ui/maintenance';
        data.action = action;
        if (action === 'info') { client.request(path, data, done); return; }
        client.request(path + '/prepare', {action:action}, function(reply) {
            if (!reply || !reply.token) { done(null); return; }
            data.token = reply.token;
            call('luna://com.webos.settingsservice/setSystemSettings', {
                app_id: appId, category: 'tvos-suite', settings: {powerRequest: 'maintenance:' + data.token}
            }, function(result) {
                if (result && result.returnValue) client.request(path, data, done);
                else done(null);
            });
        });
    }
    function deviceCommand(action, token, done) {
        // Restoring LG Home stops the Home-key service. The maintenance
        // worker remains available when the launcher is opened as an app.
        if (companionSettings.systemHome) {
            maintenanceRequest(action, {}, done);
            return;
        }
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {powerRequest: token}
        }, done);
    }
    function reloadLauncher() {
        if (reloadingLauncher) return;
        if (previewReturn || !onTv) { host.previewReloadRequested(); return; }
        reloadTimeout.start();
        refreshSettings();
        deviceCommand('restart-launcher', 'reload:' + Date.now(), function(result) {
            if (result && result.returnValue) return;
            reloadTimeout.stop();
            if (settingsOpen) host.refreshSettings();
            host.reportFailure(Ui.text('Unable to Restart Launcher'), result);
        });
    }
    property bool restartingDevice: false
    Timer {
        id: deviceRestartTimeout
        interval: previewReturn || !onTv ? 900 : 15000
        onTriggered: {
            restartingDevice = false;
            if (settingsOpen) host.refreshSettings();
            if (host.onTv && !host.previewReturn)
                host.reportFailure(Ui.text('Unable to Restart Device'), {errorText:'timeout'});
        }
    }
    function restartDevice() {
        if (restartingDevice) return;
        restartingDevice = true;
        deviceRestartTimeout.start();
        refreshSettings();
        if (previewReturn || !onTv) return;
        deviceCommand('restart-device', 'reboot:' + Date.now(), function(result) {
            if (result && result.returnValue) return;
            deviceRestartTimeout.stop();
            restartingDevice = false;
            if (settingsOpen) host.refreshSettings();
            host.reportFailure(Ui.text('Unable to Restart Device'), result);
        });
    }
    function requestStandby() {
        if (!onTv || previewReturn) return;
        deviceCommand('power-off', String(Date.now()), function(result) {
            if (!result || !result.returnValue) console.warn('Standby request failed');
        });
    }
}
