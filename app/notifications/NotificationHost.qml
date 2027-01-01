import QtQuick 2.9
import "../ui"
import "NoticeTypography.js" as Typography
import "../design/materials"
import "../design/materials/GlassLighting.js" as Lighting
import "../camera"
import "../ui/SymbolVariants.js" as Symbols

Item {
    id: notice
    property bool centerBusy: false
    property real exposure: centerBusy && !expanded ? 0 : 1
    Behavior on exposure {
        NumberAnimation { duration: notice.centerBusy ? 155 : 230; easing.type: Easing.OutCubic }
    }
    property double pausedMs: -1
    onCenterBusyChanged: {
        // Opening Control Center fulfills the profile hint, even before it enters.
        if (centerBusy && pending && pending.kind === "profile") {
            pending = null;
            if (phase === "waiting") phase = "idle";
        }
        if (!showing || sleep) return;
        if (centerBusy) {
            if (profile) { leave(); return; }
            // Other notices count only visible time and resume with at least 5 seconds.
            pausedMs=Math.max(0,deadline-Date.now());
            hold.stop();
        } else if (pausedMs>=0) {
            arm(Math.max(5000,pausedMs));
        }
    }
    property string kind: ''
    property var profileInfo:null
    property real startWidth:0
    readonly property bool profile:kind==='profile'
    readonly property bool sleep:kind==='sleep'
    readonly property bool morph:!Accessibility.reduced && startWidth>0
    readonly property bool sliding:!Accessibility.reduced && profile && !morph && phase==="entering"
    property bool returningToStatus: false
    readonly property real slotProgress:startWidth>0 && phase!=="idle" ? (phase==="leaving" && !returningToStatus ? 1 : reveal) : -1
    property string location: ''
    property string title: ''
    readonly property bool titled: companion && title.length > 0
    property string glyph: ''
    readonly property string companionSymbol: Symbols.names.indexOf(glyph) >= 0 ? glyph : ""
    readonly property bool hasBody: companion && location.length > 0
    readonly property int minimumHeight: 66
    readonly property int minimumCompanionWidth: Math.round(minimumHeight * 4.5)
    // The lock banner already scrolls at 578 × 112, or 392 × 76 in Home coordinates.
    readonly property int maximumCompanionWidth: 392
    // At 76 px tall the lock banner has a 43 px house with equal side gaps.
    readonly property int iconSize: 43
    readonly property int iconInset: companion ? 13 : 18
    readonly property int iconGap: companion ? iconInset : 12
    readonly property int copyInsets: iconInset + iconSize + iconGap + 22
    // The title fades out 20 px before the body's trailing edge.
    readonly property int titleInset: 20
    MarqueeMotion { id: copyMotion; distance: singleBody.travel || heading.travel }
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
        arm((pausedMs>=0 ? pausedMs : Math.max(0,deadline-Date.now())) + 5000);
        Qt.callLater(function() { if (!notice.expanded) viewer.active = false; });
    }
    property bool openedCamera: false
    property double deadline: 0
    function arm(milliseconds) {
        hold.stop();
        pausedMs = centerBusy ? milliseconds : -1;
        if (centerBusy) return;
        deadline = Date.now() + milliseconds;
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
            // An early press takes over an in-flight incubation immediately.
            viewer.asynchronous = false;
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
    // Prepare the full-screen controls only after the banner has settled.
    // The viewer is transparent in tile mode and reuses the doorbell decoder.
    onPhaseChanged: if (phase === "holding" && door && !viewer.active) {
        viewer.asynchronous = true;
        viewer.active = true;
    }
    property var pending: null
    property real reveal: 0

    function present(type, label, picture, video, id, icon, seconds, homeAssistantEvent, entityId, headingText) {
        if (type !== 'profile' && type !== 'screenshot' && type !== 'doorbell' && type !== 'companion' && type !== 'sleep') return;
        if (type === 'profile' && centerBusy) return;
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
        pending = {kind: type, profileInfo:type==="profile" ? picture : null, entityId: entityId || "", id: id || "", camera: camera, location: label || '', photo: nextPhoto, stream: video || '',
                   title: (headingText || "").trim(), icon: (icon || "").trim(), seconds: seconds || 10, fromHomeAssistant: !!homeAssistantEvent};
        if (expanded) return;
        if (phase === 'idle' || phase === 'waiting') {
            var home=cameraHost && !cameraHost.away && cameraHost.surface;
            startWidth=home && type!=="doorbell" && !cameraHost.pickerOpen ? home.statusWidth : 0;
            phase = 'waiting';
            if ((slotReady || startWidth>0) && pending) showPending();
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
        departure.stop();
        openedCamera = false;
        eventId = next.id;
        activeCamera = next.camera;
        cameraId = next.entityId;
        profileInfo=next.profileInfo;
        kind = next.kind;
        if (door) startWidth=0;
        fromHomeAssistant = next.fromHomeAssistant;
        location = next.location;
        title = next.title;
        copyMotion.reset();
        glyph = next.icon;
        stream = next.stream;
        var previousPhoto = photo;
        photo = next.photo;
        if (previousPhoto) previousPhoto.destroy();
        if (reveal < 1 && !entry.running) {
            phase = 'entering';
            // Retail 20 and 31: the old avatar and new icon cross in flight.
            const duration = Accessibility.reduced ? 220 : sliding ? 475 : profile ? 560 : morph ? 450 : 317;
            expand.duration = Math.max(1, Math.round(duration * (1 - reveal)));
            entry.start();
        } else if (!entry.running) {
            phase = 'holding';
        }
        // Keep the waiting banner alive until the visible phase owns it.
        pending = null;
        if (sleep) { hold.stop(); pausedMs=-1; return; }
        arm((next.camera || next.kind === 'companion') ? next.seconds * 1000 :
            next.stream && !(doorLoader.item && doorLoader.item.liveReady) ? 7500 : profile ? 4000 : 2917);
    }

    function leave() {
        viewer.active = false;
        hold.stop();
        entry.stop();
        returningToStatus = morph && !profile && !pending && !centerBusy && cameraHost &&
                            !cameraHost.away && !cameraHost.pickerOpen && !!cameraHost.statusShown;
        // The clock or another indicator may have changed while hidden.
        if (returningToStatus && reveal === 1 && cameraHost.surface)
            startWidth = cameraHost.surface.statusLayoutWidth || startWidth;
        phase = 'leaving';
        collapse.duration = Math.max(1, Math.round((returningToStatus ? 360 : 233) * reveal));
        departure.start();
    }

    onSlotReadyChanged: if (slotReady && phase === 'waiting' && pending) showPending()
    readonly property bool door: kind === 'doorbell'
    readonly property bool companion: kind === 'companion'
    readonly property real fullWidth: sleep ? (sleepBody.item ? sleepBody.item.implicitWidth : 360) :
        profile ? (profileBody.item ? profileBody.item.implicitWidth : 340) : door ? 444 : companion
        ? Math.max(minimumCompanionWidth, Math.min(maximumCompanionWidth,
                   Math.ceil(Math.max(hasBody ? singleBody.implicitWidth : 0, titled ? heading.implicitWidth + titleInset : 0)) + copyInsets)) : 320
    readonly property real travel:morph && (phase==="entering" || (returningToStatus && phase==="leaving")) ? 1-reveal : 0
    readonly property bool exchanging: !profile && travel > 0
    readonly property Item outgoingStatus: exchanging ? statusOrigin : null
    width:fullWidth-(fullWidth-Math.max(startWidth,1))*travel
    readonly property real statusHeight: 60
    height: fullHeight - (fullHeight - statusHeight) * travel
    readonly property real fullHeight: profile ? 78 : sleep ? 80 : door ? width * 9 / 16 + 72 : companion
        ? Math.max(minimumHeight, copyBlock.implicitHeight + 24) : minimumHeight
    visible: (reveal > 0 || exchanging) && exposure > 0
    scale: Accessibility.reduced ? 1 : (1 - .12*(1-exposure)) * (sliding || travel>0 ? 1 : .8+.2*reveal)
    opacity: exposure * (sliding || exchanging ? 1 : travel>0 ? Math.min(1,reveal*4) : reveal)
    transformOrigin: Item.Right
    // At 60 fps the capture reaches ~73% opacity / 95% size five frames into entry.
    SequentialAnimation {
        id: entry
        NumberAnimation {
            id: expand; target: notice; property: 'reveal'; to: 1
            easing.type: Easing.Bezier
            easing.bezierCurve: notice.sliding ? [0.17, 0.76, 0.50, 1, 1, 1] :
                                notice.profile ? [0.25, 0.79, 0.37, 1, 1, 1] :
                                notice.morph ? [0.16,0.82,0.25,1,1,1] : [0.21, 0.88, 0.39, 0.97, 1, 1]
        }
        ScriptAction { script: notice.phase = 'holding' }
    }
    SequentialAnimation {
        id: departure
        NumberAnimation {
            id: collapse; target: notice; property: 'reveal'; to: 0
            easing.type: Easing.Bezier; easing.bezierCurve: notice.returningToStatus ?
                [0.14,0.88,0.24,1,1,1] : [0.12, 0.24, 0.09, 0.98, 1, 1]
        }
        ScriptAction { script: {
            if (notice.pending) notice.showPending();
            else {
                notice.startWidth=0;
                notice.profileInfo=null;
                notice.phase = 'idle';
                if (notice.photo) notice.photo.destroy();
                notice.photo = null;
                notice.stream = "";
            }
        } }
    }
    Timer { id: hold; interval: 2917; onTriggered: notice.leave() }
    NotificationGlass {
        // Reuse the material but never hold a sampler on an idle notice.
        anchors.fill: parent
        readonly property bool drawing: !notice.door && notice.visible
        sampleSize:Qt.size(notice.fullWidth,notice.fullHeight)
        foreground: drawing && notice.hasBody ? singleBody : null
        inkOpacity: noticeContent.opacity
        inkOrigin: Qt.point(noticeContent.x + copyBlock.x, copyBlock.y + (foreground ? foreground.y : 0))
        radius: height / 2
        visible: drawing && (!!sceneSource || !notice.backdropPending)
        sceneSource: drawing ? notice.sceneSource : null
        sceneScale: notice.scale
        sceneOrigin: Qt.point(notice.x + notice.width * (1 - sceneScale),
                              notice.y + notice.height * (1 - sceneScale) / 2)
    }
    Item {
        id: bannerContents
        width:notice.fullWidth; height:notice.fullHeight
        layer.enabled:notice.travel>0
        layer.smooth:true
        layer.effect:ShaderEffect {
            property variant source
            property size extent:Qt.size(notice.fullWidth,notice.fullHeight)
            property size bounds:Qt.size(notice.width,notice.height)
            fragmentShader:"
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform highp vec2 extent;
                uniform highp vec2 bounds;
                uniform lowp float qt_Opacity;
                " + Lighting.contour + "
                void main() {
                    highp vec2 p=qt_TexCoord0*extent-.5*bounds;
                    highp float r=min(bounds.x,bounds.y)*.5;
                    highp float dist=roundDistance(abs(p)-.5*bounds+r,r);
                    gl_FragColor=texture2D(source,qt_TexCoord0)*clamp(.5-dist,0.,1.)*qt_Opacity;
                }"
        }
        Loader {
            id:sleepBody
            active:notice.sleep && notice.ownsSlot
            height:notice.height
            x:notice.travel * notice.startWidth
            opacity:notice.morph ? notice.reveal : 1
            sourceComponent:SleepNotice {
                preference:notice.buttonHint
                deadline:notice.cameraHost.deviceStatus.deadline
            }
        }
        Loader {
            id:profileBody
            active:notice.profile && !!notice.profileInfo
            width:notice.fullWidth; height:notice.height
            sourceComponent:ProfileNotice { info:notice.profileInfo; preference:notice.buttonHint }
        }
        // Keep both rows inside one mask. The old clock must not be sampled
        // as part of the glass, or it refracts back through the moving rim.
        Item {
            id: statusOrigin
            x: 35 + (notice.startWidth - 65) * Math.pow(notice.travel,.81)
            height: notice.statusHeight
            opacity: notice.travel
        }
        Row {
            id: noticeContent
            visible: !notice.door && !notice.profile && !notice.sleep
            x: notice.iconInset + notice.startWidth * notice.travel
            opacity: notice.exchanging ? notice.reveal : 1
            height: notice.fullHeight
            spacing: notice.iconGap
            SymbolIcon { visible: !notice.companion; anchors.verticalCenter:parent.verticalCenter; glyph:"notice-screenshot" }
            Item {
                visible: notice.companion
                anchors.verticalCenter: parent.verticalCenter
                anchors.alignWhenCentered: false
                width: notice.iconSize; height: width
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
                    visible: !requestedIcon.ready
                    width: parent.width; height: width
                    glyph: "home-tab"
                }
            }
            Column {
                id: copyBlock
                // At 22 px Han glyphs leave less whitespace inside the same line box.
                spacing: notice.titled && notice.hasBody && (heading.han || singleBody.han) ? 2 : 0
                y: Math.round((notice.fullHeight - height) / 2)
                width: notice.fullWidth - notice.copyInsets
                MarqueeText {
                    id: heading
                    minimumResolution: 2
                    visible: notice.titled
                    width: parent.width - notice.titleInset
                    text: notice.titled ? notice.title.replace(/[\r\n]+/g, " ") : ""
                    // A scrolling body takes priority. MarqueeText elides the idle title.
                    highlighted: notice.titled && notice.visible && !singleBody.travel
                    motion: copyMotion
                    readonly property bool han: Style.hasHan(text)
                    color: "white"; font: Style.face(Typography.bodySize, Font.Bold, han ? Typography.hanSpacing : .08)
                }
                MarqueeText {
                    id: singleBody
                    minimumResolution: 2
                    visible: notice.hasBody
                    width: parent.width
                    text: notice.companion ? notice.location.replace(/[\r\n]+/g, " ") : ""
                    highlighted: visible && notice.visible
                    motion: copyMotion
                    readonly property bool han: Style.hasHan(text)
                    color: notice.sceneSource ? "white" : Typography.bodyColor
                    font: Style.face(Typography.bodySize, Typography.bodyWeight, han ? Typography.hanSpacing : Typography.bodySpacing)
                }
                UiText {
                    visible: !notice.companion
                    width: parent.width
                    text: Ui.text('Screenshot Taken')
                    textFormat: Text.PlainText
                    color: "white"
                    font: Style.face(23, Font.DemiBold, Style.hasHan(text) ? Typography.hanSpacing : 0)
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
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
        // Incubate the banner while the status capsule leaves its slot.
        // Never start a decoder on a pending (possibly replaced) event.
        asynchronous: notice.phase === 'waiting'
        active: notice.phase === 'waiting' ? !!notice.pending && notice.pending.kind === 'doorbell' :
                                            notice.door && notice.phase !== 'idle'
        sourceComponent: DoorbellNotice {
            enlarged: notice.expanded
            buttonHint: notice.buttonHint
            sharedFeed: notice.sharedFeed
            playerComponent: notice.cameraPlayer
            stream: notice.phase === 'waiting' ? "" : notice.stream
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
