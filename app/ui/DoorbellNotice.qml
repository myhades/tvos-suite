import QtQuick 2.9
import "NoticeTypography.js" as Typography
import QtQuick.Window 2.3
import "../controlcenter"
import "../controlcenter/CameraSource.js" as CameraSource
import "../design/materials"
import "../design/materials/GlassLighting.js" as Lighting

Item {
    id: card
    property string buttonHint: "LG Magic Remote"
    property bool enlarged: false
    property url camera
    property Item preparedThumbnail
    readonly property Item thumbnailTexture: preparedThumbnail || feed
    property var stream: ""
    property url playerComponent
    property Item sharedFeed
    readonly property bool reuseFeed: !!sharedFeed && sharedFeed.active &&
        CameraSource.same(sharedFeed.description, localFeed.description) && sharedFeed.Window.window === card.Window.window
    readonly property Item decoder: reuseFeed ? sharedFeed : localFeed
    readonly property bool thumbnailReady: thumbnailTexture.status === Image.Ready
    readonly property bool liveReady: !!decoder.item && decoder.item.presentedFrame === true
    property real liveMix: liveReady ? 1 : 0
    Behavior on liveMix { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }
    property string location
    property bool backdropPending: false
    property Item sceneSource
    property point sceneOrigin
    property real sceneScale: 1
    readonly property real videoHeight: width * 9 / 16
    readonly property real corner: width * 0.10
    readonly property string title: Ui.text('Someone is at the door')
    readonly property var instruction: Ui.text('Press %1 for full screen', '\ufffc').split('\ufffc')
    Accessible.role: Accessible.AlertMessage
    Accessible.name: location ? location + ' — ' + title : title

    CameraStream {
        id: localFeed
        width: card.enlarged ? 1920 : card.width; height: width * 9 / 16
        endpoint: card.stream
        nativePlayer: card.playerComponent
        requirePresentedFrame: true
        requested: !card.reuseFeed
    }
    Image {
        id: feed
        cache: false
        source: card.camera
        asynchronous: true
        visible: false
        smooth: true
    }
    ShaderEffect {
        width: parent.width; height: card.videoHeight
        property variant cameraTexture: card.thumbnailTexture
        property variant movingTexture: card.liveReady ? card.decoder.texture : card.thumbnailTexture
        property real movingMix: card.liveReady ? card.liveMix : 0
        property real movingAspect: card.liveReady ? card.decoder.item.frameAspect : 1
        property bool hasPicture: card.thumbnailReady
        property size px: Qt.size(width, height)
        property real corner: card.corner
        property real videoHeight: card.videoHeight
        property size crop: {
            var aspect = card.thumbnailTexture.implicitWidth / Math.max(1, card.thumbnailTexture.implicitHeight);
            var target = width / videoHeight;
            return Qt.size(Math.min(1, target / Math.max(0.01, aspect)), Math.min(1, aspect / target));
        }
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform lowp float qt_Opacity;
            uniform sampler2D cameraTexture;
            uniform sampler2D movingTexture;
            uniform lowp float movingMix;
            uniform highp float movingAspect;
            uniform bool hasPicture;
            uniform highp vec2 px;
            uniform highp vec2 crop;
            uniform highp float corner;
            uniform highp float videoHeight;
            " + Lighting.contour + "
            void main() {
                highp vec2 p = qt_TexCoord0 * px;
                highp vec2 halfSize = px * 0.5 + vec2(0.0, corner);
                highp vec2 edge = abs(p - halfSize) - halfSize + corner;
                highp float dist = roundDistance(edge, corner);
                lowp float mask = clamp(0.5 - dist, 0.0, 1.0);
                if (mask <= 0.0) { gl_FragColor = vec4(0.0); return; }
                lowp vec3 color;
                highp vec2 uv = p / vec2(px.x, videoHeight);
                color = hasPicture ? texture2D(cameraTexture, (uv - 0.5) * crop + 0.5).rgb : vec3(0.10);
                if (movingMix > 0.0) {
                    highp float ratio = px.x / max(0.001, videoHeight * movingAspect);
                    highp vec2 fit = min(vec2(1.0), vec2(ratio, 1.0 / ratio));
                    color = mix(color, texture2D(movingTexture, (uv - 0.5) * fit + 0.5).rgb, movingMix);
                }
                gl_FragColor = vec4(color * mask, mask) * qt_Opacity;
            }"
    }
    NotificationGlass {
        foreground: footerContent
        y: card.videoHeight; width: card.width; height: card.height - y
        radius: card.corner
        joinedTop: true
        visible: !!sceneSource || !card.backdropPending
        sceneSource: card.sceneSource
        sceneScale: card.sceneScale
        sceneOrigin: Qt.point(card.sceneOrigin.x, card.sceneOrigin.y + y * sceneScale)
    }
    Rectangle {
        anchors.right: parent.right; anchors.rightMargin: 14
        y: card.videoHeight - height - 13
        width: Math.max(63, liveLabel.implicitWidth + 20); height: 28; radius: height / 2
        color: '#ff9f0a'; visible: card.liveReady; opacity: card.liveMix
        UiText {
            id: liveLabel
            anchors.centerIn: parent; text: Ui.text('LIVE')
            color: 'white'; font.pixelSize: 19; font.weight: Font.DemiBold
        }
    }
    Item {
        id: footerContent
        anchors.left: parent.left; anchors.right: parent.right
        y: card.videoHeight; height: parent.height - y
        SymbolIcon {
            x: 30; anchors.verticalCenter: parent.verticalCenter
            glyph: "notice-doorbell"
        }
        Column {
            x: 78; width: parent.width - x - 20
            // Optical line centres in the 72 px footer are 23.5 and 49 px.
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 2
            UiText {
                width: parent.width; text: card.title; elide: Text.ElideRight
                color: 'white'; font.pixelSize: 21; font.weight: Font.Bold
            }
            Row {
                id: hint
                // The doorbell's keycap and instruction have equal contrast in the reference frame.
                readonly property color ink: Typography.bodyColor
                readonly property string copy: card.instruction.join("")
                spacing: Ui.language.indexOf('zh') === 0 ? 3 : 6
                UiText {
                    text: card.instruction[0].trim(); color: hint.ink
                    font.pixelSize: Typography.bodySize
                    font.weight: Typography.bodyWeight(hint.copy)
                    font.letterSpacing: Typography.bodySpacing(hint.copy)
                }
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 21; height: width
                    Image {
                        id: keyArtwork
                        visible: false
                        source: RemoteButtons.hintSource('expandDoorbell', card.buttonHint)
                        smooth: true
                    }
                    ShaderEffect {
                        // Allow the outer antialiasing ramp to extend past the layout box.
                        anchors.fill: parent; anchors.margins: -2
                        opacity: hint.ink.a
                        visible: keyArtwork.status === Image.Ready
                        property variant source: keyArtwork
                        property real diameter: parent.width
                        fragmentShader: "
                            varying highp vec2 qt_TexCoord0;
                            uniform sampler2D source;
                            uniform highp float diameter;
                            uniform lowp float qt_Opacity;
                            void main() {
                                highp vec2 p = (qt_TexCoord0 - 0.5) * (diameter + 4.0);
                                highp float r = length(p);
                                highp float disc = 1.0 - smoothstep(-0.80, 0.80, r - diameter * 0.5);
                                highp float ink = 0.0;
                                if (r < diameter * 0.43) {
                                    // Integrate the original negative strokes over the pixel area.
                                    for (int y = 0; y < 6; ++y) {
                                        for (int x = 0; x < 6; ++x) {
                                            highp vec2 offset = (vec2(float(x),float(y)) - 2.5) * 0.20;
                                            ink += 1.0 - texture2D(source, 0.5 + (p + offset) / diameter).a;
                                        }
                                    }
                                    ink = min(1.0, ink * (1.45 / 36.0));
                                }
                                gl_FragColor = vec4(vec3(1.0 - ink), 1.0) * (disc * qt_Opacity);
                            }"
                    }
                }
                UiText {
                    text: card.instruction[1].trim(); color: hint.ink
                    font.pixelSize: Typography.bodySize
                    font.weight: Typography.bodyWeight(hint.copy)
                    font.letterSpacing: Typography.bodySpacing(hint.copy)
                }
            }
        }
    }
}
