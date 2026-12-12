import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import WebOSServices 1.0

Item {
    id: monitor
    property string applicationId
    signal changed(real value, int direction, bool receiver, bool muted, bool pending)
    property string route: ""
    property real level: -1
    property bool muted: false
    property bool initialized: false
    property string lastKey: ""
    property double lastKeyAt: 0
    property double lastReportAt: 0
    property bool reportNeedsKey: false
    property bool awaitingReceiver: false
    readonly property bool receiver: /(^|_)(arc|earc|hdmi|cec)($|_)/i.test(route)
    function report(data) {
        if (!data || !data.returnValue) return;
        var status=data.volumeStatus || data;
        var routeId=String(status.soundOutput || data.soundOutput || status.scenario || data.scenario || "");
        var value=status.volume;
        var absolute=typeof value==="number" && value>=0 && value<=100 ? value/100 : -1;
        var silent=typeof status.muteStatus==="boolean" ? status.muteStatus : !!status.muted;
        var sameRoute=initialized && (!routeId || !route || routeId===route);
        if (sameRoute && absolute < 0) absolute = level;
        if (sameRoute && typeof status.muteStatus !== "boolean" && typeof status.muted !== "boolean") silent = muted;
        var moved=absolute!==level || silent!==muted;
        var direction=absolute<level ? -1 : 1;
        if (routeId) route=routeId;
        level=absolute; muted=silent; initialized=true;
        if (!sameRoute) awaitingReceiver = false;
        if (sameRoute && moved) {
            lastReportAt=Date.now();
            var delayedReply = awaitingReceiver && lastReportAt-lastKeyAt < 1400;
            awaitingReceiver = false;
            reportNeedsKey=!delayedReply && lastReportAt-lastKeyAt>190;
            if (reportNeedsKey) monitor.changed(level,direction,receiver,muted,false);
            else monitor.updateLevel(level,muted);
        }
    }
    signal updateLevel(real value, bool muted)
    Service {
        id: audio; appId: monitor.applicationId
        Component.onCompleted: call('luna://com.webos.audio','/getVolume','{"subscribe":true}')
        onResponse: { try { monitor.report(JSON.parse(payload)); } catch(e) {} }
    }
    // LG still receives the original remote event. On some HDMI outputs the
    // receiver reports only a relative step, or reports a level after the key.
    FolderListModel {
        id: keys; folder:"file:///tmp/tvos-suite-app-frames/commands"
        nameFilters:["*.volume"]; showDirs:false; sortField:FolderListModel.Name
        onCountChanged:Qt.callLater(monitor.readKey)
        onStatusChanged:if(status===FolderListModel.Ready) Qt.callLater(monitor.readKey)
    }
    Connections { target:keys; onRowsInserted:Qt.callLater(monitor.readKey); onDataChanged:Qt.callLater(monitor.readKey) }
    function readKey() {
        if (!keys.count) return;
        var token=keys.get(keys.count-1,"fileName");
        if (!token || token===lastKey) return;
        lastKey=token;
        var parts=token.split("-"), age=Date.now()-Number(parts[0]);
        if (parts.length!==3 || !isFinite(age) || age<0 || age>550 || !initialized) return;
        lastKeyAt=Date.now();
        if (reportNeedsKey && lastKeyAt-lastReportAt<80) { reportNeedsKey=false; return; }
        reportNeedsKey=false;
        awaitingReceiver=receiver;
        changed(level,parts[2]==="down.volume" ? -1 : 1,receiver,muted,receiver);
    }
}
