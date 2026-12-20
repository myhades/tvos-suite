import QtQuick 2.9
import "../ui"
import "NoticeTypography.js" as Typography
import "../design/materials"
import "../camera"
import "../ui/SymbolVariants.js" as Symbols

Item {
    id: notice
    property string kind: ''
    property string location: ''
    property string title: ''
    readonly property bool titled: companion && title.length > 0
    property string glyph: ''
    readonly property string companionSymbol: Symbols.names.indexOf(glyph) >= 0 ? glyph : ""
    property bool multiline: false
    readonly property bool hasBody: companion && location.length > 0
    readonly property int minimumHeight: 66
    readonly property int minimumCompanionWidth: Math.round(minimumHeight * 4.5)
    readonly property int maximumCompanionWidth: 600
    readonly property int iconInset: companion ? 23 : 18
    readonly property int copyInsets: iconInset + 43 + 12 + 22
    // The title fades out 20 px before the body's trailing edge.
    readonly property int titleInset: 20
    MarqueeMotion { id: copyMotion; distance: Math.max(heading.travel, singleBody.travel) }
    property bool backdropPending: false
    property Item sceneSource
    property Item photo
    property var stream: ""
    property Item sharedFeed
    property url cameraPlayer
    property string lastEventId: ''
    property string buttonHint: "LG Magic Remote"
    property string activeCamera: ""
    property string eventId: ""
    property var cameraHost
    property string cameraId
    readonly property bool showing: phase === "entering" || phase === "holding"
    readonly property string visibleId: fromHomeAssistant && showing ? eventId : ""
    readonly property bool canExpand: door && showing && !!doorLoader.item
    readonly property bool expanded: !!viewer.item && viewer.item.expanded
    readonly property string fullScreenCameraId: expanded && viewer.item.layout==="full" ?
        (viewer.item.center.device ? viewer.item.center.device.id : cameraId) : ""
    onExpandedChanged: if (!expanded && viewer.active && showing) {
        arm(Math.max(0, deadline - Date.now()) + 5000);
        Qt.callLater(function() { if (!notice.expanded) viewer.active = false; });
    }
    property bool openedCamera: false
    property double deadline: 0
    function arm(milliseconds) {
        deadline = Date.now() + milliseconds;
        hold.stop();
        if (!expanded) {
            hold.interval = milliseconds;
            hold.start();
        }
    }
    function toggleCamera() {
        if (!canExpand) return false;
        if (expanded) {
            viewer.item.close();
        } else {
            entry.stop();
            phase = "holding";
            reveal = 1;
            viewer.active = true;
            if (!viewer.item) return false;
            openedCamera = true;
            hold.stop();
            viewer.item.open();
        }
        return true;
    }
    function cameraKey(key, okay, repeat) {
        if (expanded) viewer.item.navigate(key, false, okay, repeat);
    }
    function renewDoorbell(id, seconds) {
        if (pending && pending.camera && pending.id === id) {
            pending.seconds = seconds;
        } else if (activeCamera && visibleId && visibleId === id) {
            arm(seconds * 1000);
        }
    }
    function dismiss() {
        if (expanded && viewer.item.mode==="accessories") {
            viewer.item.navigate(Qt.Key_Back, true, false, false);
            return true;
        }
        if (expanded && viewer.item.layout !== "tile") return toggleCamera();
        if (!showing) return false;
        leave();
        return true;
    }
    property bool doNotDisturb: false
    property bool fromHomeAssistant: false
    property bool slotReady: true
    readonly property bool ownsSlot: phase !== 'idle'
    property string phase: 'idle'
    property var pending: null
    property real reveal: 0

    function present(type, label, picture, video, id, icon, seconds, homeAssistantEvent, entityId, headingText, wrapBody) {
        if (type !== 'screenshot' && type !== 'doorbell' && type !== 'companion') return;
        if (homeAssistantEvent && doNotDisturb) return;
        var camera = "";
        if (homeAssistantEvent && type === 'doorbell') {
            camera = entityId || (video && video.url) || label || "doorbell";
            if (id && lastEventId === id) return;
            lastEventId = id || "";
            seconds = seconds || 30;
            if (pending && pending.camera === camera) {
                pending.seconds = seconds;
                pending.id = id;
                return;
            }
            if (visibleId && activeCamera === camera) {
                // Keep the existing decoder, thumbnail, and reveal phase intact.
                eventId = id;
                renewDoorbell(id, seconds);
                return;
            }
        }
        if (pending && pending.photo) pending.photo.destroy();
        var nextPhoto = type === 'doorbell' && picture ? thumbnail.createObject(notice, {source: picture}) : null;
        pending = {kind: type, entityId: entityId || "", id: id || "", camera: camera, location: label || '', photo: nextPhoto, stream: video || '',
                   title: (headingText || "").trim(), multiline: !!wrapBody, icon: (icon || "").trim(), seconds: seconds || 10, fromHomeAssistant: !!homeAssistantEvent};
        if (expanded) return;
        if (phase === 'idle' || phase === 'waiting') {
            phase = 'waiting';
            if (slotReady && pending) showPending();
        } else if (type === kind) {
            showPending();
        } else if (phase !== 'leaving') {
            leave();
        }
    }

    onDoNotDisturbChanged: if (doNotDisturb) {
        if (pending && pending.fromHomeAssistant) {
            if (pending.photo) pending.photo.destroy();
            pending = null;
            if (phase === 'waiting') phase = 'idle';
        }
        if (fromHomeAssistant && (phase === 'entering' || phase === 'holding')) leave();
    }

    function showPending() {
        var next = pending;
        pending = null;
        departure.stop();
        openedCamera = false;
        eventId = next.id;
        activeCamera = next.camera;
        cameraId = next.entityId;
        kind = next.kind;
        fromHomeAssistant = next.fromHomeAssistant;
        location = next.location;
        title = next.title;
        multiline = next.multiline;
        copyMotion.reset();
        glyph = next.icon;
        stream = next.stream;
        var previousPhoto = photo;
        photo = next.photo;
        if (previousPhoto) previousPhoto.destroy();
        if (reveal < 1 && !entry.running) {
            phase = 'entering';
            expand.duration = Math.max(1, Math.round(317 * (1 - reveal)));
            entry.start();
        } else if (!entry.running) {
            phase = 'holding';
        }
        arm((next.camera || next.kind === 'companion') ? next.seconds * 1000 :
            next.stream && !(doorLoader.item && doorLoader.item.liveReady) ? 7500 : 2917);
    }

    function leave() {
        viewer.active = false;
        hold.stop();
        entry.stop();
        phase = 'leaving';
        collapse.duration = Math.max(1, Math.round(233 * reveal));
        departure.start();
    }

    onSlotReadyChanged: if (slotReady && phase === 'waiting' && pending) showPending()
    readonly property bool door: kind === 'doorbell'
    readonly property bool companion: kind === 'companion'
    width: door ? 444 : companion
        ? Math.max(minimumCompanionWidth, Math.min(maximumCompanionWidth,
                   Math.ceil(Math.max(hasBody ? singleBody.implicitWidth : 0, titled ? heading.implicitWidth + titleInset : 0)) + copyInsets)) : 320
    readonly property int extraLines: multiline && hasBody ? Math.max(0, message.lineCount - 1) : 0
    readonly property real copyPadding: 24 + Math.min(12, 6 * extraLines)
    height: door ? width * 9 / 16 + 72 : companion
        ? Math.max(minimumHeight, copyBlock.implicitHeight + copyPadding) : minimumHeight
    visible: reveal > 0
    scale: 0.80 + 0.20 * reveal
    opacity: reveal
    transformOrigin: Item.Right
    // At 60 fps the capture reaches ~73% opacity / 95% size five frames into entry.
    SequentialAnimation {
        id: entry
        NumberAnimation {
            id: expand; target: notice; property: 'reveal'; to: 1
            easing.type: Easing.Bezier; easing.bezierCurve: [0.21, 0.88, 0.39, 0.97, 1, 1]
        }
        ScriptAction { script: notice.phase = 'holding' }
    }
    SequentialAnimation {
        id: departure
        NumberAnimation {
            id: collapse; target: notice; property: 'reveal'; to: 0
            easing.type: Easing.Bezier; easing.bezierCurve: [0.12, 0.24, 0.09, 0.98, 1, 1]
        }
        ScriptAction { script: {
            if (notice.pending) notice.showPending();
            else {
                notice.phase = 'idle';
                if (notice.photo) notice.photo.destroy();
                notice.photo = null;
                notice.stream = "";
            }
        } }
    }
    Timer { id: hold; interval: 2917; onTriggered: notice.leave() }
    Loader {
        anchors.fill: parent
        active: !notice.door && notice.visible
        sourceComponent: NotificationGlass {
            foreground: noticeContent
            radius: height / 2
            visible: !!sceneSource || !notice.backdropPending
            sceneSource: notice.sceneSource
            sceneScale: notice.scale
            sceneOrigin: Qt.point(notice.x + notice.width * (1 - sceneScale),
                                  notice.y + notice.height * (1 - sceneScale) / 2)
        }
    }
    Row {
        id: noticeContent
        visible: !notice.door; x:notice.iconInset; height:notice.height; spacing:12
        SymbolIcon { visible: !notice.companion; anchors.verticalCenter:parent.verticalCenter; glyph:"notice-screenshot" }
        Item {
            visible: notice.companion
            anchors.verticalCenter: parent.verticalCenter
            width: 43; height: 43
            SymbolIcon {
                id: requestedIcon
                anchors.centerIn: parent
                width: 35; height: width
                profile: "notice"; mode: "mono"
                symbol: notice.companionSymbol
            }
            SymbolIcon {
                anchors.centerIn: parent
                anchors.alignWhenCentered: false
                anchors.verticalCenterOffset: -2
                visible: !requestedIcon.ready
                width: 43; height: width
                glyph: "home-tab"
            }
        }
        Column {
            id: copyBlock
            // At 22 px Han glyphs leave less whitespace inside the same line box.
            spacing: notice.titled && notice.hasBody && (heading.han || singleBody.han) ? 2 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: notice.width - notice.copyInsets
            MarqueeText {
                id: heading
                visible: notice.titled
                width: parent.width - notice.titleInset
                text: notice.titled ? notice.title.replace(/[\r\n]+/g, " ") : ""
                highlighted: notice.titled && notice.visible
                motion: copyMotion
                readonly property bool han: Typography.containsHan(text)
                color: "white"; font.pixelSize: 22
                font.weight: han ? Font.DemiBold : Font.Bold
                font.letterSpacing: han ? .15 : .7
            }
            MarqueeText {
                id: singleBody
                visible: notice.hasBody && !notice.multiline
                width: parent.width
                text: notice.companion ? notice.location.replace(/[\r\n]+/g, " ") : ""
                highlighted: visible && notice.visible
                motion: copyMotion
                readonly property bool han: Typography.containsHan(text)
                color: Typography.bodyColor; font.pixelSize: Typography.bodySize
                font.weight: Typography.bodyWeight(text)
                font.letterSpacing: Typography.bodySpacing(text)
            }
            UiText {
                id: message
                visible: !notice.companion || (notice.hasBody && notice.multiline)
                width: parent.width
                text: notice.companion ? (notice.multiline ? notice.location : "") : Ui.text('Screenshot Taken')
                textFormat: Text.PlainText
                color: notice.companion ? singleBody.color : "white"
                font.pixelSize: notice.companion ? singleBody.font.pixelSize : 23
                font.weight: notice.companion ? singleBody.font.weight : Font.DemiBold
                font.letterSpacing: notice.companion ? singleBody.font.letterSpacing : 0
                wrapMode: notice.companion ? Text.Wrap : Text.NoWrap
                maximumLineCount: notice.companion ? 32 : 1
                elide: Text.ElideRight
            }
        }
    }
    // Start decoding the event image while the status capsule still owns the slot.
    Component {
        id: thumbnail
        Image { visible: false; asynchronous: true; cache: false; smooth: true; sourceSize.width: 640 }
    }
    Loader {
        id: doorLoader
        // Do not reveal a second stationary camera underneath the returning frame.
        opacity: !viewer.item ? 1 : viewer.item.layout === "tile" ?
            Math.max(0, 1 - (viewer.item.chrome + viewer.item.gridBackdrop) * 5) : viewer.item.panelVisibility
        anchors.fill: parent
        active: notice.door && notice.phase !== 'idle' && notice.phase !== 'waiting'
        sourceComponent: DoorbellNotice {
            enlarged: notice.expanded
            buttonHint: notice.buttonHint
            sharedFeed: notice.sharedFeed
            playerComponent: notice.cameraPlayer
            stream: notice.stream
            onLiveReadyChanged: if (!notice.fromHomeAssistant && liveReady && notice.ownsSlot && notice.phase !== 'leaving') {
                if (!notice.openedCamera) notice.arm(2917);
            }
            backdropPending: notice.backdropPending
            preparedThumbnail: notice.photo
            location: notice.location
            sceneSource: notice.sceneSource
            sceneScale: notice.scale
            sceneOrigin: Qt.point(notice.x + notice.width * (1 - sceneScale),
                                  notice.y + notice.height * (1 - sceneScale) / 2)
        }
    }
    // Keep both views in the same window and reuse the live texture during the flight.
    Loader {
        id: viewer
        active: false
        x: -notice.x; y: -notice.y
        width: notice.parent ? notice.parent.width : 0
        height: notice.parent ? notice.parent.height : 0
        sourceComponent: CameraViewer {
            id: full
            fromDoorbell: true
            tileOrigin: Qt.point(notice.x, notice.y)
            tileWidth: notice.width
            tileOpacity: 0
            preparedStill: center.original ? notice.photo : null
            imageSource: center.snapshot.url || ""
            center: Item {
                id: proxy
                parent: full
                readonly property var host: notice.cameraHost
                readonly property var cameraHost: host
                readonly property Item cameraBackground: host && !host.away && !host.externalCenter ? host.cameraBackground : null
                readonly property var door: host ? host.viewerCameras.filter(function(c) {
                    return notice.cameraId ? c.id === notice.cameraId :
                        c.stream && notice.stream && c.stream.url && c.stream.url === notice.stream.url;
                })[0] || null : null
                readonly property var cameraDevices: door ? host.viewerCameras : [null]
                property string selectedId: ""
                readonly property var device: cameraDevices.filter(function(c) { return c && c.id===selectedId; })[0] || door
                readonly property bool original: device===door
                readonly property var snapshot: original ? ({}) : device.snapshot || host.cameraSnapshots[device.id] || ({})
                readonly property Item cameraFeed: gridFeed(cameraIndex)
                function cameraStep(delta) {
                    var target=cameraDevices[cameraIndex+delta];
                    if (target) selectedId=target.id;
                }
                function gridFeed(i) {
                    if (cameraDevices[i]===door) return doorLoader.item ? doorLoader.item.decoder : null;
                    return i < extraFeeds.count ? extraFeeds.itemAt(i) : null;
                }
                Repeater {
                    id: extraFeeds
                    model: proxy.cameraDevices.length
                    delegate: CameraStream {
                        readonly property var entry: proxy.cameraDevices[index]
                        requested: !!entry && entry!==proxy.door && (full.inGrid || entry===proxy.device)
                        endpoint: entry ? entry.stream : ""
                        nativePlayer: notice.cameraPlayer
                        width: index===proxy.cameraIndex ? 1920 : 568; height: width*9/16
                    }
                }
                readonly property string cameraName: device ? device.title : notice.location || Ui.text("Front Door")
                readonly property string cameraSymbol: device ? device.symbol || "" : "video.doorbell.fill"
                readonly property var cameraAccessories: device && device.accessories || []
                readonly property string cameraRoom: device ? device.room || "" : ""
                readonly property int cameraChoices: cameraDevices.length
                readonly property int cameraIndex: Math.max(0,cameraDevices.indexOf(device))
                readonly property double snapshotTime: Number(snapshot.timestamp || 0)
                readonly property bool canPinCamera: !!device && host.cameraPiPEnabled && !host.controlCenterOpen
                readonly property int pinCorner: host ? host.pinCorner : 0
                readonly property Item scene: notice.sceneSource
                readonly property bool sampledBackground: true
                readonly property bool pointerEnabled: !!host && host.pointerEnabled
                readonly property bool opened: false
                readonly property string page: ""
                function cameraOpened() {}
                function accessoryRequested(id) { if (device) host.toggleCameraAccessory(device, id); }
                function pinRequested(still) {
                    if (canPinCamera) host.pinDoorbell(device.id, still);
                    notice.leave();
                }
            }
        }
    }
}
