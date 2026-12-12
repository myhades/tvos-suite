import QtQuick 2.9
import "../design/materials"
import "../controlcenter"
import "../data/HomeAppearance.js" as Appearance

Item {
    id: notice
    property string kind: ''
    property string location: ''
    property string glyph: ''
    readonly property string companionSymbol: Appearance.noticeSymbol(glyph)
    readonly property int minimumHeight: 66
    readonly property int minimumCompanionWidth: Math.round(minimumHeight * 4.5)
    readonly property int maximumCompanionWidth: 600
    TextMetrics { id: naturalMessage; font: message.font; text: notice.companion ? notice.location : "" }
    property bool backdropPending: false
    property Item sceneSource
    property Item photo
    property var stream: ""
    property Item sharedFeed
    property url cameraPlayer
    property string lastEventId: ''
    property bool doNotDisturb: false
    property bool fromHomeAssistant: false
    property bool slotReady: true
    readonly property bool ownsSlot: phase !== 'idle'
    property string phase: 'idle'
    property var pending: null
    property real reveal: 0

    function present(type, label, picture, video, id, icon, seconds, homeAssistantEvent) {
        if (type !== 'screenshot' && type !== 'doorbell' && type !== 'companion') return;
        if (homeAssistantEvent && doNotDisturb) return;
        if (homeAssistantEvent && type === 'doorbell' && id) {
            if (lastEventId === id) return;
            lastEventId = id;
        }
        if (pending && pending.photo) pending.photo.destroy();
        var nextPhoto = type === 'doorbell' && picture ? thumbnail.createObject(notice, {source: picture}) : null;
        pending = {kind: type, location: label || '', photo: nextPhoto, stream: video || '',
                   icon: icon || '', seconds: seconds || 10, fromHomeAssistant: !!homeAssistantEvent};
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
        kind = next.kind;
        fromHomeAssistant = next.fromHomeAssistant;
        location = next.location;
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
        hold.interval = next.kind === 'companion' ? next.seconds * 1000 :
            next.stream && !(doorLoader.item && doorLoader.item.liveReady) ? 7500 : 2917;
        hold.restart();
    }

    function leave() {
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
        ? Math.max(minimumCompanionWidth, Math.min(maximumCompanionWidth, Math.ceil(naturalMessage.advanceWidth) + 95)) : 320
    height: door ? width * 9 / 16 + 72 : companion ? Math.max(minimumHeight, message.implicitHeight + 24) : minimumHeight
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
            radius: height / 2
            visible: !!sceneSource || !notice.backdropPending
            sceneSource: notice.sceneSource
            sceneScale: notice.scale
            sceneOrigin: Qt.point(notice.x + notice.width * (1 - sceneScale),
                                  notice.y + notice.height * (1 - sceneScale) / 2)
        }
    }
    Row {
        visible: !notice.door; x:18; height:notice.height; spacing:12
        Image { visible: !notice.companion; anchors.verticalCenter:parent.verticalCenter; width:43; height:43; source:'../../assets/ui/notice-screenshot.png'; fillMode:Image.PreserveAspectFit; smooth:true; mipmap:true }
        Item {
            visible: notice.companion
            anchors.verticalCenter: parent.verticalCenter
            width: 43; height: 43
            HomeSymbol {
                anchors.centerIn: parent
                width: 31; height: 31
                visible: !!notice.companionSymbol
                symbol: notice.companionSymbol
            }
            UiText {
                anchors.centerIn: parent
                visible: !notice.companionSymbol
                text: notice.glyph
                textFormat: Text.PlainText
                color: "white"
                font.pixelSize: 29
                layer.enabled: visible
                layer.effect: ShaderEffect {
                    property variant source
                    fragmentShader: "varying highp vec2 qt_TexCoord0; uniform sampler2D source; uniform lowp float qt_Opacity;
                        void main(){gl_FragColor=vec4(texture2D(source,qt_TexCoord0).a)*qt_Opacity;}"
                }
            }
        }
        UiText {
            id: message
            anchors.verticalCenter:parent.verticalCenter; width:notice.width-95
            text:notice.companion ? notice.location : Ui.text('Screenshot Taken')
            textFormat: Text.PlainText
            color:'white'; font.pixelSize:23; font.weight:Font.DemiBold
            wrapMode: notice.companion ? Text.Wrap : Text.NoWrap
            maximumLineCount: notice.companion ? 4 : 1
            elide:Text.ElideRight
        }
    }
    // Start decoding the event image while the status capsule still owns the slot.
    Component {
        id: thumbnail
        Image { visible: false; asynchronous: true; cache: false; smooth: true; sourceSize.width: 640 }
    }
    Loader {
        id: doorLoader
        anchors.fill: parent
        active: notice.door && notice.phase !== 'idle' && notice.phase !== 'waiting'
        sourceComponent: DoorbellNotice {
            sharedFeed: notice.sharedFeed
            playerComponent: notice.cameraPlayer
            stream: notice.stream
            onLiveReadyChanged: if (liveReady && notice.ownsSlot && notice.phase !== 'leaving') {
                hold.interval = 2917;
                hold.restart();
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
}
