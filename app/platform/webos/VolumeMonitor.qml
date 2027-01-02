import QtQuick 2.9
import Qt.labs.folderlistmodel 2.11
import WebOSServices 1.0

Item {
    id: monitor
    property string applicationId
    signal changed(real value, int direction, bool receiver, bool muted, bool pending)
    property bool replacing: false
    property string fallbackRoute: ""
    property string reportedRoute: ""
    readonly property string route: reportedRoute || fallbackRoute
    property real level: -1
    property bool muted: false
    property bool muteKnown: false
    property bool initialized: false
    property string lastKey: ""
    property double lastKeyAt: 0
    readonly property bool receiver: /(^|_)(arc|earc|hdmi|cec)($|_)/i.test(route) && !/airplay/i.test(route)
    property real arcLevel: -1
    property bool externalControl: false
    readonly property bool useArcLevel: externalControl && receiver
    function readArc() {
        if (!levels.count) return;
        var name = levels.get(0, "fileName") || "";
        var value = Number(name.split(".")[0]);
        arcLevel = name && value >= 0 && value <= 100 ? value / 100 : -1;
        if (!useArcLevel) return;
        level = arcLevel;
        if (replacing) updateLevel(level, muted);
    }
    function report(data) {
        if (!data || !data.returnValue) return;
        var status=data.volumeStatus || data;
        var scenario=String(status.scenario || data.scenario || "");
        var routeId=String(status.soundOutput || data.soundOutput ||
            (/airplay|speaker|bluetooth|headphone|optical|(^|_)(bt|arc|earc|hdmi|cec)($|_)/i.test(scenario) ? scenario : ""));
        var value=status.volume;
        var absolute=typeof value==="number" && value>=0 && value<=100 ? value/100 : -1;
        var silent=typeof status.muteStatus==="boolean" ? status.muteStatus : !!status.muted;
        var sameRoute=initialized && (!routeId || !route || routeId===route);
        if (typeof status.externalDeviceControl === "boolean" && typeof status.volumeSyncable === "boolean")
            externalControl = status.externalDeviceControl && !status.volumeSyncable;
        else if (!sameRoute) externalControl = false;
        if (sameRoute && absolute < 0) absolute = level;
        var hasMute = typeof status.muteStatus === "boolean" || typeof status.muted === "boolean";
        var toggled = sameRoute && muteKnown && hasMute && silent !== muted;
        if (sameRoute && !hasMute) silent = muted;
        muteKnown = hasMute || (sameRoute && muteKnown);
        if (routeId) reportedRoute=routeId;
        level=useArcLevel ? arcLevel : absolute; muted=silent; initialized=true;
        // A mute edge is a confirmed state change, never a relative CEC step.
        if (replacing && toggled) {
            changed(level, 0, receiver, muted, false);
            return;
        }
        // A report may arrive before the key marker, or several times after it.
        // It must never count as a second press or restart the HUD timeout.
        if (replacing && (sameRoute || Date.now()-lastKeyAt<1400)) monitor.updateLevel(level,muted);
    }
    signal updateLevel(real value, bool muted)
    Service {
        id: audio; appId: monitor.applicationId
        Component.onCompleted: call('luna://com.webos.service.audio','/master/getVolume','{"subscribe":true}')
        onResponse: { try { monitor.report(JSON.parse(payload)); } catch(e) {} }
    }
    FolderListModel {
        id: levels; folder: keys.folder
        nameFilters: ["*.arc-level"]; showDirs: false
        onCountChanged: Qt.callLater(monitor.readArc)
        onStatusChanged: if (status === FolderListModel.Ready) Qt.callLater(monitor.readArc)
    }
    Connections {
        target: levels
        onRowsInserted: Qt.callLater(monitor.readArc)
        onDataChanged: Qt.callLater(monitor.readArc)
    }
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
        if (parts.length!==3 || !isFinite(age) || age<0 || age>550 || !replacing) return;
        press(parts[2]==="down.volume" ? -1 : 1);
    }
    function press(direction) {
        if (!replacing) return;
        lastKeyAt=Date.now();
        changed(level,direction,receiver,muted,receiver);
    }
}
