import QtQuick 2.9

Item {
    id: adapter
    property var host
    property var cameras: []
    property url cameraImage
    property var cameraStream
    property var backups
    property var readIcons
    property bool privacy: false
    property bool automatic: false
    readonly property bool chooserSelected: Qt.application.arguments.indexOf("--home-chooser-selected") >= 0
    readonly property bool homeChooser: chooserSelected || Qt.application.arguments.indexOf("--home-chooser") >= 0
    property bool useHome: true

    function togglePrivacy() { save.start(); }
    Timer {
        id: save
        interval: 800
        onTriggered: {
            adapter.privacy = !adapter.privacy;
            adapter.host.privacySaving = false;
            adapter.host.refreshCompanionSettings();
        }
    }

    function refreshIcons(job) {
        reload.job = job;
        reload.interval = job.interval;
        reload.restart();
    }
    Timer {
        id: reload
        property var job
        onTriggered: {
            var token = job.requestId;
            var local = adapter.readIcons && adapter.readIcons();
            if (local && local.installed) {
                adapter.host.receiveInventory(local.installed);
                job.finish(token, 'preview');
            } else job.finish(token, 'failed');
        }
    }
}
