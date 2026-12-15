import QtQuick 2.9
import QtQuick.Window 2.3
import "../ui"
import "../shelf"
import "../shelf/ShelfMotion.js" as Motion
import "CameraSource.js" as CameraSource

Item {
    id: frame
    property Item videoFeed
    property url imageSource
    property real corner: 42
    property real badgeOpacity: 1
    // Keep the outgoing identity until both labels disappear. Dots stay visible.
    property real turnBadgeOpacity: 1
    property var outgoingBadges: null
    readonly property real labelOpacity: badgeOpacity * turnBadgeOpacity
    readonly property bool labelLive: outgoingBadges ? outgoingBadges.live : streaming
    readonly property bool labelAge: outgoingBadges ? outgoingBadges.showAge : !streaming && hasStill && snapshotTime > 0
    function currentBadges() {
        return {name: cameraName, symbol: displaySymbol, live: streaming, showAge: labelAge, age: age.text};
    }
    property bool bottomBadges: false
    property bool nameVisible: true
    property color matte: "transparent"
    property Item preparedStill
    readonly property Item still: preparedStill || feed
    readonly property bool hasStill: still.status === Image.Ready
    readonly property bool needsBackdrop: (streaming || hasStill) &&
        Math.abs(cameraPicture.imageAspect * height - width) > 1
    readonly property alias picture: cameraPicture
    property string cameraName: Ui.text("Front Door")
    property string cameraSymbol
    readonly property string displaySymbol: cameraSymbol || "video.fill"
    property bool selected: false
    property real outlineStrength: 1
    property double snapshotTime: 0
    property int pageCount: 0
    property int pageIndex: 0
    property int turnDirection: 0
    property real turnProgress: 1
    property url outgoingImage
    signal pageRequested(int direction)
    Image {
        id: feed
        source: frame.imageSource
        visible: false
        asynchronous: true
        smooth: true
        mipmap: true
    }
    Image { id: outgoing; source: frame.outgoingImage; visible: false; smooth: true }
    readonly property bool streaming: !!videoFeed && videoFeed.Window.window===frame.Window.window &&
                                      !!videoFeed.item && videoFeed.item.hasFrame
    function snapshot(done) { return cameraPicture.grabToImage(done, Qt.size(568,320)); }
    ShaderEffect {
        id: cameraPicture
        anchors.fill: parent
        property variant source: frame.streaming ? frame.videoFeed.texture : frame.still
        property bool available: frame.streaming || frame.hasStill
        property size px: Qt.size(width,height)
        property real corner: frame.corner
        property real outline: frame.selected ? 2.5 : 0
        property real lineAlpha:frame.outlineStrength
        property variant oldPicture: outgoing
        property bool oldAvailable: outgoing.status === Image.Ready
        property real seam: Motion.pageEdge(frame.turnDirection, frame.turnProgress)
        property real turn: frame.turnDirection
        property real progress: frame.turnProgress
        property real partTravel: Motion.pageTravel
        // A preloaded snapshot requests width only. sourceSize.height can still be -1.
        property real imageAspect: frame.streaming ? frame.videoFeed.item.frameAspect :
            frame.still.implicitWidth / Math.max(1, frame.still.implicitHeight)
        property color matte: frame.matte
        fragmentShader: "varying highp vec2 qt_TexCoord0;
            uniform highp vec2 px; uniform highp float corner; uniform highp float outline; uniform highp float imageAspect;
            uniform sampler2D source; uniform lowp vec4 matte; uniform lowp float lineAlpha; uniform bool available; uniform lowp float qt_Opacity;
            uniform sampler2D oldPicture; uniform bool oldAvailable; uniform highp float turn;
            uniform highp float seam; uniform highp float progress; uniform highp float partTravel;
            void main() {
                highp vec2 p=(qt_TexCoord0-.5)*px;
                highp vec2 q=abs(p)-px*.5+corner;
                highp float d=length(max(q,0.))+min(max(q.x,q.y),0.)-corner;
                highp float ratio=px.x/max(1.,px.y*imageAspect);
                highp vec2 raw=qt_TexCoord0-vec2(turn*(1.-progress)*partTravel,0.);
                highp vec2 uv=(raw-.5)*max(vec2(1.),vec2(ratio,1./max(.001,ratio)))+.5;
                bool inside=all(greaterThanEqual(uv,vec2(0.))) && all(lessThanEqual(uv,vec2(1.)));
                // Decoded RGB camera surfaces may leave the alpha byte unspecified.
                // Only the fitted margins transmit the glass behind the camera.
                lowp vec4 pixel=available ? (inside ? vec4(texture2D(source,uv).rgb,1.) : matte) : vec4(.10,.11,.12,1.);
                if (turn != 0. && (qt_TexCoord0.x-seam)*turn < 0.)
                    pixel=oldAvailable ? vec4(texture2D(oldPicture,qt_TexCoord0+vec2(turn*progress*partTravel,0.)).rgb,1.) :
                        vec4(.10,.11,.12,1.);
                pixel=mix(pixel,vec4(1.),lineAlpha*step(.1,outline)*smoothstep(-outline-.5,-outline+.5,d));
                gl_FragColor=pixel*clamp(.5-d,0.,1.)*qt_Opacity;
            }"
    }
    SymbolIcon {
        visible: !frame.streaming && !frame.hasStill && !frame.turnDirection
        anchors.centerIn: parent
        width: Math.min(78,frame.width*.105); height: width; profile: "camera"; symbol: frame.displaySymbol; ink: "#97a0a8"
    }
    CameraGlass {
        id: ageGlass
        visible: frame.labelAge && opacity > 0
        anchors.right: parent.right; anchors.rightMargin: 17; y: frame.bottomBadges ? frame.height-height-16 : 17
        height: 30; width: age.implicitWidth + 18; opacity: frame.labelOpacity
        picture: cameraPicture
        property double now: Date.now()
        onVisibleChanged: if (visible) now = Date.now()
        Timer { interval: 1000; repeat: true; running: ageGlass.visible; onTriggered: ageGlass.now = Date.now() }
        UiText {
            id: age; anchors.centerIn: parent; color: "#292b2e"; font.pixelSize: 20; font.weight: Font.Medium
            text: frame.outgoingBadges ? frame.outgoingBadges.age : CameraSource.snapshotAge(frame.snapshotTime, ageGlass.now, Ui.language)
        }
    }
    Rectangle {
        visible: frame.labelLive && opacity > 0
        anchors.right:parent.right; anchors.rightMargin:17; y:frame.bottomBadges ? frame.height-height-16 : 17
        height:30; width:liveLabel.implicitWidth+19; radius:height/2; color:"#ff9f0a"; opacity:frame.labelOpacity
        UiText { id:liveLabel; anchors.centerIn:parent; text:Ui.text("LIVE"); color:"white"; font.pixelSize:21; font.weight:Font.DemiBold }
    }
    CameraGlass {
        visible: frame.nameVisible && opacity > 0
        x: 17; y: frame.bottomBadges ? frame.height-height-16 : 17
        height: 30; width: Math.min(frame.width * .60, caption.implicitWidth + 42)
        opacity: frame.labelOpacity; picture: cameraPicture
        Rectangle {
            x: 4; anchors.verticalCenter: parent.verticalCenter
            width: 22; height: width; radius: width/2; color: "#4b5155"
            SymbolIcon {
                anchors.centerIn: parent
                anchors.alignWhenCentered: false
                // Center the visible mark inside the circle at this small size.
                anchors.horizontalCenterOffset: symbol === "video.doorbell.fill" ? 1.1 : symbol === "video.fill" ? .7 : 0
                anchors.verticalCenterOffset: symbol === "web.camera.fill" ? .5 : 0
                profile: "cameraBadge"
                width: symbol === "web.camera.fill" ? 16 : 13; height: width
                symbol: frame.outgoingBadges ? frame.outgoingBadges.symbol : frame.displaySymbol; ink: "#dce0e2"
            }
        }
        UiText { id: caption; x: 32; width: Math.max(0,parent.width - x - 10)
            anchors.verticalCenter: parent.verticalCenter
            text: frame.outgoingBadges ? frame.outgoingBadges.name : frame.cameraName
            elide: Text.ElideRight
            textFormat: Text.PlainText; font.pixelSize: 20; font.weight: Font.Medium; color: "#292b2e" }
    }
    CameraGlass {
        visible: frame.pageCount > 1 && opacity > 0
        dark: true; picture: cameraPicture; z: 1
        opacity: frame.badgeOpacity
        anchors.horizontalCenter: parent.horizontalCenter
        y: frame.height - height - 13; height: 25; width: dots.width + 26
        PageDots {
            id: dots; anchors.centerIn: parent; count: frame.pageCount; current: frame.pageIndex
            dotSize: 8; spacing: 11; idleOpacity: .34
        }
        MouseArea { anchors.fill: parent; onClicked: frame.pageRequested(mouse.x < width/2 ? -1 : 1) }
    }
}
